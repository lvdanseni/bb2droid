// SPDX-License-Identifier: Apache-2.0
// Copyright The bb2droid Authors
//
// The imsIF server: see q20-ims.h for the design. This file implements the wire protocol of
// RilImsWire.java (qcom32-volte), the client behaviour of RilImsCoreClient.java, and the modem
// poller over the fork's QMI client (qmi.c). Everything here must survive -Wall -Wextra -Werror.

#include "q20-ims.h"

#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/un.h>
#include <unistd.h>

#include "qmi.h"

#ifdef Q20_RIL_HOST
#define QLOG(...) do { fprintf(stderr, "Q20IMS "); fprintf(stderr, __VA_ARGS__); fprintf(stderr, "\n"); } while (0)
#else
#define LOG_TAG "Q20IMS"
#include <cutils/sockets.h>
#include <log/log.h>
#define QLOG(...) __android_log_buf_print(LOG_ID_RADIO, ANDROID_LOG_INFO, LOG_TAG, __VA_ARGS__)
#endif

// ---------------------------------------------------------------------------
// Protocol constants (RilImsWire.java)
// ---------------------------------------------------------------------------

#define IMS_MAX_FRAME 16384u
#define IMS_MSG_REQUEST 1
#define IMS_MSG_RESPONSE 2
#define IMS_MSG_UNSOL 3

#define IMS_REQ_REGISTRATION_STATE 1
#define IMS_REQ_DIAL 2
#define IMS_REQ_ANSWER 3
#define IMS_REQ_HANGUP 4
#define IMS_REQ_LAST_CALL_FAIL_CAUSE 5
#define IMS_REQ_GET_CURRENT_CALLS 6
#define IMS_REQ_QUERY_SERVICE_STATUS 29

#define IMS_UNSOL_CALL_STATE_CHANGED 201
#define IMS_UNSOL_IMS_NETWORK_STATE_CHANGED 204
#define IMS_UNSOL_SRV_STATUS_UPDATE 210
#define IMS_UNSOL_RADIO_STATE_CHANGED 213

#define IMS_REG_REGISTERED 1
#define IMS_REG_NOT_REGISTERED 2
#define IMS_REG_REGISTERING 3

#define IMS_STATUS_DISABLED 0
#define IMS_STATUS_ENABLED 2

#define IMS_RADIO_TECH_LTE 14

#define IMS_RADIO_STATE_OFF 0
#define IMS_RADIO_STATE_ON 10

// RIL_E_REQUEST_NOT_SUPPORTED: what the client expects for requests the fork does not serve.
#define IMS_ERR_NOT_SUPPORTED 6

// The client checks the server's peer uid against 1001 (radio); we do the same to its connections.
#define IMS_PEER_UID 1001

#define IMS_POLL_PERIOD_S 15
#define IMS_QMI_TIMEOUT_MS 5000

// ---------------------------------------------------------------------------
// Small protobuf writer
// ---------------------------------------------------------------------------

struct pbuf {
    uint8_t b[512];
    size_t n;
};

static void pb_varint(struct pbuf *p, uint64_t v)
{
    while (v > 0x7f) {
        p->b[p->n++] = (uint8_t)(v & 0x7f) | 0x80;
        v >>= 7;
    }
    p->b[p->n++] = (uint8_t)v;
}

static void pb_key(struct pbuf *p, int field, int wt)
{
    pb_varint(p, ((uint32_t)field << 3) | (uint32_t)wt);
}

static void pb_uint(struct pbuf *p, int field, uint32_t v)
{
    pb_key(p, field, 0);
    pb_varint(p, v);
}

static void pb_fixed32(struct pbuf *p, int field, uint32_t v)
{
    pb_key(p, field, 5);
    p->b[p->n++] = (uint8_t)v;
    p->b[p->n++] = (uint8_t)(v >> 8);
    p->b[p->n++] = (uint8_t)(v >> 16);
    p->b[p->n++] = (uint8_t)(v >> 24);
}

static void pb_bytes(struct pbuf *p, int field, const struct pbuf *in)
{
    pb_key(p, field, 2);
    pb_varint(p, in->n);
    memcpy(p->b + p->n, in->b, in->n);
    p->n += in->n;
}

// ---------------------------------------------------------------------------
// Frame codec (RilImsWire.encodeFrame / decodeFrame)
// ---------------------------------------------------------------------------

// Builds [4-byte big-endian body length][tag length byte][MsgTag][payload] into out; returns the
// wire length, or 0 when it does not fit (payloads here are a few dozen bytes at most).
static size_t ims_frame(uint8_t *out, size_t cap, uint32_t token, int type, int id, int error,
                        const uint8_t *payload, size_t payload_len)
{
    struct pbuf tag = { .n = 0 };
    pb_fixed32(&tag, 1, token);
    pb_uint(&tag, 2, (uint32_t)type);
    pb_uint(&tag, 3, (uint32_t)id);
    pb_uint(&tag, 4, (uint32_t)error);
    size_t body = 1 + tag.n + payload_len;
    if (body < 2 || body > IMS_MAX_FRAME - 4 || 4 + body > cap)
        return 0;
    out[0] = (uint8_t)(body >> 24);
    out[1] = (uint8_t)(body >> 16);
    out[2] = (uint8_t)(body >> 8);
    out[3] = (uint8_t)body;
    out[4] = (uint8_t)tag.n;
    memcpy(out + 5, tag.b, tag.n);
    memcpy(out + 5 + tag.n, payload, payload_len);
    return 4 + body;
}

struct ims_tag {
    int ok;
    uint32_t token, type, id, error;
};

// The flexible int of ProtoReader.readIntFlexible: varint (wt 0), 64-bit fixed (wt 1, low half
// wins), 32-bit fixed (wt 5); anything else is skipped by the Java reader too.
static int tag_int(const uint8_t *b, size_t n, size_t *pos, int wt, uint32_t *out)
{
    if (wt == 0) {
        uint64_t v = 0;
        int shift = 0;
        while (*pos < n) {
            uint8_t c = b[*pos];
            (*pos)++;
            v |= (uint64_t)(c & 0x7f) << shift;
            if (!(c & 0x80))
                break;
            shift += 7;
            if (shift > 63)
                return -1;
        }
        *out = (uint32_t)v;
        return 0;
    }
    if (wt == 5) {
        if (n - *pos < 4)
            return -1;
        *out = (uint32_t)b[*pos] | ((uint32_t)b[*pos + 1] << 8) | ((uint32_t)b[*pos + 2] << 16) |
               ((uint32_t)b[*pos + 3] << 24);
        *pos += 4;
        return 0;
    }
    if (wt == 1) {
        if (n - *pos < 8)
            return -1;
        *out = (uint32_t)b[*pos] | ((uint32_t)b[*pos + 1] << 8) | ((uint32_t)b[*pos + 2] << 16) |
               ((uint32_t)b[*pos + 3] << 24);
        *pos += 8;
        return 0;
    }
    return -1;
}

static void tag_skip(const uint8_t *b, size_t n, size_t *pos, int wt)
{
    if (wt == 0) {
        while (*pos < n && (b[*pos] & 0x80))
            (*pos)++;
        if (*pos < n)
            (*pos)++;
        return;
    }
    size_t w = wt == 1 ? 8 : wt == 5 ? 4 : 0;
    if (w && n - *pos >= w)
        *pos += w;
}

// Parses [len][taglen][tag][payload]; on success *payload/*payload_len point into wire.
static int ims_parse(const uint8_t *wire, size_t wire_len, struct ims_tag *t,
                     const uint8_t **payload, size_t *payload_len)
{
    if (wire_len < 6 || wire_len > IMS_MAX_FRAME)
        return -1;
    size_t body = ((size_t)wire[0] << 24) | ((size_t)wire[1] << 16) | ((size_t)wire[2] << 8) |
                  (size_t)wire[3];
    if (body + 4 != wire_len || body < 2)
        return -1;
    size_t tag_len = wire[4];
    if (tag_len < 1 || 5 + tag_len > wire_len)
        return -1;
    const uint8_t *tag = wire + 5;
    size_t pos = 0;
    int have = 0;
    memset(t, 0, sizeof(*t));
    while (pos < tag_len) {
        // The protobuf key: one varint, field number and wire type.
        uint32_t key = 0;
        int shift = 0;
        while (pos < tag_len) {
            uint8_t c = tag[pos];
            pos++;
            key |= (uint32_t)(c & 0x7f) << shift;
            if (!(c & 0x80))
                break;
            shift += 7;
            if (shift > 31)
                return -1;
        }
        int field = (int)(key >> 3);
        int wt = (int)(key & 7);
        uint32_t v = 0;
        if (field >= 1 && field <= 4) {
            if (tag_int(tag, tag_len, &pos, wt, &v) != 0)
                return -1;
            (&t->token)[field - 1] = v;
            have |= 1 << (field - 1);
        } else {
            tag_skip(tag, tag_len, &pos, wt);
        }
    }
    if (have != 0xf)
        return -1;
    *payload = wire + 5 + tag_len;
    *payload_len = wire_len - 5 - tag_len;
    return 0;
}

// ---------------------------------------------------------------------------
// Payload builders
// ---------------------------------------------------------------------------

// Registration {1: state, 4: tech}: the client reads state (field 1) and radioTech (field 4).
static size_t ims_reg_payload(uint8_t *out, size_t cap, int state, int tech)
{
    struct pbuf p = { .n = 0 };
    pb_uint(&p, 1, (uint32_t)state);
    if (state == IMS_REG_REGISTERED)
        pb_uint(&p, 4, (uint32_t)tech);
    if (p.n > cap)
        return 0;
    memcpy(out, p.b, p.n);
    return p.n;
}

// ServiceStatusList {2: [ServiceInfo{1: isValid, 2: type, 3: callType, 4: status,
// 7: AccessTech{1: mode, 2: status, 3: restricted}}]}; one voice entry, enabled or not.
static size_t ims_svc_payload(uint8_t *out, size_t cap, int voice_on_lte)
{
    struct pbuf access = { .n = 0 };
    pb_uint(&access, 1, IMS_RADIO_TECH_LTE);
    pb_uint(&access, 2, voice_on_lte ? IMS_STATUS_ENABLED : IMS_STATUS_DISABLED);
    pb_uint(&access, 3, 0);
    struct pbuf info = { .n = 0 };
    pb_uint(&info, 1, 1);                       // isValid
    pb_uint(&info, 2, 1);                       // type: SERVICE_TYPE_VOICE
    pb_uint(&info, 3, 0);                       // callType: IMS_CALL_TYPE_VOICE
    pb_uint(&info, 4, voice_on_lte ? IMS_STATUS_ENABLED : IMS_STATUS_DISABLED);
    pb_bytes(&info, 7, &access);
    struct pbuf p = { .n = 0 };
    pb_bytes(&p, 2, &info);
    if (p.n > cap)
        return 0;
    memcpy(out, p.b, p.n);
    return p.n;
}

static size_t ims_radio_state_payload(uint8_t *out, size_t cap, int on)
{
    struct pbuf p = { .n = 0 };
    pb_uint(&p, 1, on ? IMS_RADIO_STATE_ON : IMS_RADIO_STATE_OFF);
    if (p.n > cap)
        return 0;
    memcpy(out, p.b, p.n);
    return p.n;
}

// ---------------------------------------------------------------------------
// Shared state and the client set
// ---------------------------------------------------------------------------

#define IMS_MAX_CLIENTS 4

struct ims_client {
    int fd;
    pthread_mutex_t send_mu;
};

struct ims_state {
    pthread_mutex_t mu;
    int radio_ready;        // the RIL's radio is up
    int reg_state;          // imsIF REG_STATE_*
    int tech;               // RIL radio technology of the network, carried as the registration tech
    int voice_on_lte;       // the modem's IMS voice service is enabled and registered
    int nclients;
    struct ims_client *clients[IMS_MAX_CLIENTS];
};

static struct ims_state g_ims = {
    .mu = PTHREAD_MUTEX_INITIALIZER,
    .radio_ready = 0,
    .reg_state = IMS_REG_NOT_REGISTERED,
    .tech = 0,
    .voice_on_lte = 0,
    .nclients = 0,
};

static void ims_send_frame(struct ims_client *c, uint32_t token, int type, int id, int error,
                          const uint8_t *payload, size_t payload_len)
{
    uint8_t out[IMS_MAX_FRAME];
    size_t n = ims_frame(out, sizeof(out), token, type, id, error, payload, payload_len);
    if (!n)
        return;
    pthread_mutex_lock(&c->send_mu);
    size_t off = 0;
    while (off < n) {
        ssize_t w = write(c->fd, out + off, n - off);
        if (w <= 0) {
            if (w < 0 && (errno == EINTR))
                continue;
            break;
        }
        off += (size_t)w;
    }
    pthread_mutex_unlock(&c->send_mu);
}

// Broadcasts one unsolicited frame to every client; called with g_ims.mu NOT held (send takes the
// client's send lock, and the read loop answers requests under it).
static void ims_broadcast(int id, const uint8_t *payload, size_t payload_len)
{
    pthread_mutex_lock(&g_ims.mu);
    for (int i = 0; i < g_ims.nclients; i++)
        ims_send_frame(g_ims.clients[i], 0, IMS_MSG_UNSOL, id, 0, payload, payload_len);
    pthread_mutex_unlock(&g_ims.mu);
}

// The one state change path: anything that moved goes to the clients as an unsolicited frame.
static void ims_apply_state(int radio_ready, int reg_state, int tech, int voice_on_lte,
                            int announce_radio)
{
    pthread_mutex_lock(&g_ims.mu);
    int radio_changed = g_ims.radio_ready != radio_ready;
    int reg_changed = g_ims.reg_state != reg_state || g_ims.tech != tech;
    int svc_changed = g_ims.voice_on_lte != voice_on_lte;
    g_ims.radio_ready = radio_ready;
    g_ims.reg_state = reg_state;
    g_ims.tech = tech;
    g_ims.voice_on_lte = voice_on_lte;
    pthread_mutex_unlock(&g_ims.mu);

    uint8_t pl[64];
    size_t n;
    if (announce_radio && radio_changed) {
        n = ims_radio_state_payload(pl, sizeof(pl), radio_ready);
        if (n)
            ims_broadcast(IMS_UNSOL_RADIO_STATE_CHANGED, pl, n);
    }
    if (reg_changed) {
        n = ims_reg_payload(pl, sizeof(pl), reg_state, tech);
        if (n)
            ims_broadcast(IMS_UNSOL_IMS_NETWORK_STATE_CHANGED, pl, n);
    }
    if (svc_changed) {
        n = ims_svc_payload(pl, sizeof(pl), voice_on_lte);
        if (n)
            ims_broadcast(IMS_UNSOL_SRV_STATUS_UPDATE, pl, n);
    }
}

// ---------------------------------------------------------------------------
// Serving one connection
// ---------------------------------------------------------------------------

static void ims_answer(struct ims_client *c, uint32_t token, int id, int error,
                       const uint8_t *payload, size_t payload_len)
{
    ims_send_frame(c, token, IMS_MSG_RESPONSE, id, error, payload, payload_len);
}

// Reads exactly one frame (4-byte length first) or reports the connection's end. Frames arrive as
// whole writes from the client (LocalSocketTransport writes one buffer), but a stream never
// promises that, so the reader loops.
static ssize_t ims_read_frame(int fd, uint8_t *buf, size_t cap)
{
    uint8_t len[4];
    size_t got = 0;
    while (got < 4) {
        ssize_t r = read(fd, len + got, 4 - got);
        if (r <= 0)
            return (ssize_t)r;
        got += (size_t)r;
    }
    size_t body = ((size_t)len[0] << 24) | ((size_t)len[1] << 16) | ((size_t)len[2] << 8) |
                  (size_t)len[3];
    if (body < 2 || body > IMS_MAX_FRAME - 4 || 4 + body > cap)
        return -1;
    memcpy(buf, len, 4);
    got = 4;
    while (got < 4 + body) {
        ssize_t r = read(fd, buf + got, 4 + body - got);
        if (r <= 0)
            return (ssize_t)r;
        got += (size_t)r;
    }
    return (ssize_t)got;
}

static void *ims_client_thread(void *arg)
{
    struct ims_client *c = arg;
    uint8_t buf[IMS_MAX_FRAME];
    const uint8_t *payload;
    size_t payload_len;
    struct ims_tag t;

    pthread_mutex_lock(&g_ims.mu);
    int radio = g_ims.radio_ready;
    int reg = g_ims.reg_state;
    int tech = g_ims.tech;
    pthread_mutex_unlock(&g_ims.mu);

    // The client's bootstrap: RADIO_STATE_ON within 350 ms, else it falls back to polling.
    uint8_t pl[64];
    size_t n = ims_radio_state_payload(pl, sizeof(pl), radio);
    if (n)
        ims_send_frame(c, 0, IMS_MSG_UNSOL, IMS_UNSOL_RADIO_STATE_CHANGED, 0, pl, n);
    n = ims_reg_payload(pl, sizeof(pl), reg, tech);
    if (n)
        ims_send_frame(c, 0, IMS_MSG_UNSOL, IMS_UNSOL_IMS_NETWORK_STATE_CHANGED, 0, pl, n);

    for (;;) {
        ssize_t r = ims_read_frame(c->fd, buf, sizeof(buf));
        if (r <= 0)
            break;
        if (ims_parse(buf, (size_t)r, &t, &payload, &payload_len) != 0)
            continue;
        if (t.type != IMS_MSG_REQUEST)
            continue;
        pthread_mutex_lock(&g_ims.mu);
        int st_reg = g_ims.reg_state, st_tech = g_ims.tech, st_voice = g_ims.voice_on_lte;
        pthread_mutex_unlock(&g_ims.mu);
        if (t.id == IMS_REQ_REGISTRATION_STATE) {
            n = ims_reg_payload(pl, sizeof(pl), st_reg, st_tech);
            ims_answer(c, t.token, t.id, 0, pl, n);
        } else if (t.id == IMS_REQ_QUERY_SERVICE_STATUS) {
            n = ims_svc_payload(pl, sizeof(pl), st_voice);
            ims_answer(c, t.token, t.id, 0, pl, n);
        } else if (t.id == IMS_REQ_GET_CURRENT_CALLS) {
            ims_answer(c, t.token, t.id, 0, (const uint8_t *)"", 0);
        } else {
            // Dial, answer, hangup, DTMF, hold, resume, fail cause: phase one answers
            // REQUEST_NOT_SUPPORTED (call control comes later, over QMI voice).
            ims_answer(c, t.token, t.id, IMS_ERR_NOT_SUPPORTED, (const uint8_t *)"", 0);
        }
    }

    QLOG("ims client gone");
    pthread_mutex_lock(&g_ims.mu);
    for (int i = 0; i < g_ims.nclients; i++) {
        if (g_ims.clients[i] == c) {
            g_ims.clients[i] = g_ims.clients[g_ims.nclients - 1];
            g_ims.nclients--;
            break;
        }
    }
    pthread_mutex_unlock(&g_ims.mu);
    close(c->fd);
    pthread_mutex_destroy(&c->send_mu);
    free(c);
    return NULL;
}

static void *ims_accept_thread(void *arg)
{
    int lfd = (int)(intptr_t)arg;
    for (;;) {
        int fd = accept(lfd, NULL, NULL);
        if (fd < 0) {
            if (errno == EINTR)
                continue;
            QLOG("accept failed (%d); the ims server stands down", errno);
            return NULL;
        }
        // The peer must be the radio user, as the client checks our uid too (RilImsCoreClient
        // requires uid 1001). On the host every tester shares the uid, so the check is skipped.
#ifndef Q20_RIL_HOST
        uint8_t cred[12];
        socklen_t clen = sizeof(cred);
        if (getsockopt(fd, SOL_SOCKET, SO_PEERCRED, cred, &clen) != 0 || clen < 8) {
            close(fd);
            continue;
        }
        uint32_t uid = (uint32_t)cred[4] | ((uint32_t)cred[5] << 8) | ((uint32_t)cred[6] << 16) |
                       ((uint32_t)cred[7] << 24);
        if (uid != IMS_PEER_UID) {
            QLOG("ims connect from uid %u refused", uid);
            close(fd);
            continue;
        }
#endif
        struct ims_client *c = calloc(1, sizeof(*c));
        if (!c) {
            close(fd);
            continue;
        }
        c->fd = fd;
        pthread_mutex_init(&c->send_mu, NULL);
        int full = 0;
        pthread_mutex_lock(&g_ims.mu);
        if (g_ims.nclients >= IMS_MAX_CLIENTS)
            full = 1;
        else
            g_ims.clients[g_ims.nclients++] = c;
        pthread_mutex_unlock(&g_ims.mu);
        if (full) {
            QLOG("too many ims clients; one refused");
            pthread_mutex_destroy(&c->send_mu);
            close(fd);
            free(c);
            continue;
        }
        pthread_t th;
        if (pthread_create(&th, NULL, ims_client_thread, c) == 0) {
            pthread_detach(th);
        } else {
            pthread_mutex_lock(&g_ims.mu);
            g_ims.nclients--;
            pthread_mutex_unlock(&g_ims.mu);
            close(fd);
            pthread_mutex_destroy(&c->send_mu);
            free(c);
        }
    }
}

// ---------------------------------------------------------------------------
// The modem poller (IMSA over the fork's QMI client)
// ---------------------------------------------------------------------------

static int g_imsa_client = -1;
static int g_ims_stopped;

// QMI IMSA GET_REGISTRATION_STATUS answer: result TLV 0x02, legacy registration u8 in 0x10, the
// registration status u32 in 0x12 (imsa_decode_reg_status of the official tool). The exact enum of
// the modem is logged so the on-device values calibrate the mapping.
static void ims_poll_once(void)
{
    struct qmi_msg m;
    int qerr;
    int rc = qmi_request(QMI_SVC_IMSA, (uint8_t)g_imsa_client, 0x0020, NULL, 0, &m, &qerr,
                         IMS_QMI_TIMEOUT_MS);
    if (rc != 0) {
        if (rc != -ETIMEDOUT)
            QLOG("imsa reg query rc=%d qerr=%d", rc, qerr);
        return;
    }
    int registered = 0, registering = 0;
    const uint8_t *v;
    uint16_t l;
    v = qmi_tlv(&m, 0x02, &l);
    if (v && l >= 2 && qmi_le16(v) != 0) {
        QLOG("imsa reg refused qmi_err=%d", qmi_le16(v));
        return;
    }
    v = qmi_tlv(&m, 0x10, &l);
    int legacy = v && l >= 1 ? v[0] : -1;
    v = qmi_tlv(&m, 0x12, &l);
    uint32_t status = v && l >= 4 ? qmi_le32(v) : 0xffffffffu;
    QLOG("imsa reg legacy=%d status=%u", legacy, status);
    if (legacy == 1 || status == 1)
        registered = 1;
    else if (status == 2 || status == 3)
        registering = 1;

    int voice = 0;
    rc = qmi_request(QMI_SVC_IMSA, (uint8_t)g_imsa_client, 0x0021, NULL, 0, &m, &qerr,
                     IMS_QMI_TIMEOUT_MS);
    if (rc == 0) {
        v = qmi_tlv(&m, 0x02, &l);
        if (v && l >= 2 && qmi_le16(v) == 0) {
            v = qmi_tlv(&m, 0x11, &l); // voip status: 0 disabled, 1 partial, 2 enabled
            if (v && l >= 4) {
                uint32_t vs = qmi_le32(v);
                QLOG("imsa svc voip=%u", vs);
                voice = (vs == 1 || vs == 2) ? 1 : 0;
            }
        }
    }
    if (!registered)
        voice = 0;

    pthread_mutex_lock(&g_ims.mu);
    int tech = g_ims.tech;
    pthread_mutex_unlock(&g_ims.mu);
    ims_apply_state(1, registered ? IMS_REG_REGISTERED : (registering ? IMS_REG_REGISTERING
                                                                      : IMS_REG_NOT_REGISTERED),
                    tech, voice, 0);
}

static void *ims_poller_thread(void *arg)
{
    (void)arg;
    int logged_refusal = 0;
    for (;;) {
        if (g_ims_stopped)
            return NULL;
        pthread_mutex_lock(&g_ims.mu);
        int clients = g_ims.nclients;
        pthread_mutex_unlock(&g_ims.mu);
        if (clients == 0) {
            // Nobody listens: the poller works only for connected imsIF clients, and while it
            // waits the modem's IMSA client ID comes back (nothing of the modem is held for a
            // server with no one on the other end).
            if (g_imsa_client >= 0) {
                qmi_release_client(QMI_SVC_IMSA, (uint8_t)g_imsa_client);
                g_imsa_client = -1;
                QLOG("imsa client given back: no imsIF client");
            }
            sleep(1);
            continue;
        }
        if (g_imsa_client < 0) {
            g_imsa_client = qmi_get_client(QMI_SVC_IMSA);
            if (g_imsa_client < 0) {
                if (!logged_refusal) {
                    QLOG("imsa client refused (%d); the modem IMS status is unknown to the ims "
                         "server (kernel boot word q20_modem_allow?)", g_imsa_client);
                    logged_refusal = 1;
                }
            } else {
                logged_refusal = 0;
                QLOG("imsa client %d", g_imsa_client);
            }
        }
        if (g_imsa_client >= 0) {
            int alive;
            pthread_mutex_lock(&g_ims.mu);
            alive = g_ims.radio_ready;
            pthread_mutex_unlock(&g_ims.mu);
            if (alive)
                ims_poll_once();
        }
        sleep(IMS_POLL_PERIOD_S);
    }
    return NULL; /* not reached */
}

// ---------------------------------------------------------------------------
// Startup
// ---------------------------------------------------------------------------

#ifndef Q20_RIL_HOST
static int ims_listen_device(void)
{
    // The stock vendor RIL creates /dev/socket/qmux_radio/rild_ims0 itself (socket_local_server
    // makes the qmux_radio directory for the dotted name); so does the fork.
    int fd = socket_local_server("qmux_radio/rild_ims0", ANDROID_SOCKET_NAMESPACE_RESERVED,
                                 SOCK_STREAM);
    return fd;
}
#endif /* !Q20_RIL_HOST */

#ifdef Q20_RIL_HOST
static int ims_listen_host(void)
{
    const char *path = getenv("Q20_IMS_LISTEN_PATH");
    if (!path || !path[0])
        return -1;
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0)
        return -1;
    struct sockaddr_un a;
    memset(&a, 0, sizeof(a));
    a.sun_family = AF_UNIX;
    if (strlen(path) >= sizeof(a.sun_path)) {
        close(fd);
        return -1;
    }
    strcpy(a.sun_path, path);
    unlink(path);
    if (bind(fd, (struct sockaddr *)&a, sizeof(a)) != 0 || listen(fd, 4) != 0) {
        close(fd);
        return -1;
    }
    return fd;
}
#endif /* Q20_RIL_HOST */

void q20_ims_start(void)
{
#ifdef Q20_RIL_HOST
    int lfd = ims_listen_host();
#else
    int lfd = ims_listen_device();
#endif
    if (lfd < 0) {
        QLOG("no ims listen socket; the imsIF server stands down");
        return;
    }
    pthread_t th;
    if (pthread_create(&th, NULL, ims_accept_thread, (void *)(intptr_t)lfd) == 0) {
        pthread_detach(th);
        QLOG("imsIF server listening");
    } else {
        close(lfd);
    }
    if (pthread_create(&th, NULL, ims_poller_thread, NULL) == 0)
        pthread_detach(th);
}

void q20_ims_on_radio(int ready)
{
    ims_apply_state(ready, IMS_REG_NOT_REGISTERED, 0, 0, 1);
}

void q20_ims_stop(void)
{
    g_ims_stopped = 1;
    if (g_imsa_client > 0)
        qmi_release_client(QMI_SVC_IMSA, (uint8_t)g_imsa_client);
    g_imsa_client = -1;
}

void q20_ims_on_network(int reg, int ps_reg, int rat)
{
    (void)reg;
    (void)ps_reg;
    pthread_mutex_lock(&g_ims.mu);
    int tech_changed = g_ims.tech != rat;
    g_ims.tech = rat;
    int registered = g_ims.reg_state == IMS_REG_REGISTERED;
    pthread_mutex_unlock(&g_ims.mu);
    if (tech_changed && registered) {
        uint8_t pl[64];
        size_t n = ims_reg_payload(pl, sizeof(pl), IMS_REG_REGISTERED, rat);
        if (n)
            ims_broadcast(IMS_UNSOL_IMS_NETWORK_STATE_CHANGED, pl, n);
    }
}
