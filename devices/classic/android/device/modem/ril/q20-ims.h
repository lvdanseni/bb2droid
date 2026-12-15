// SPDX-License-Identifier: Apache-2.0
// Copyright The bb2droid Authors
//
// The imsIF server: qcom32ims (the fork's VoLTE app, a client of the stock vendor RIL's
// /dev/socket/qmux_radio/rild_ims0 protobuf socket) talks to us through the same socket. The stock
// libril-qc-qmi-1.so creates that socket itself at startup (docs/guide of the official VoLTE tool:
// "由高通 libril-qc-qmi-1.so 启动创建"), so the fork's RIL creates it too — no init.rc socket
// directive needed. The wire protocol is RilImsWire.java of the qcom32-volte repository, byte for
// byte: a 4-byte big-endian frame length, one tag-length byte, the MsgTag protobuf (token fixed32,
// type, id, error) and the payload protobuf.
//
// The registration state the server reports comes from the modem: a poller thread queries IMSA
// (QMI service 0x21, allowed read-only by kernel patch 0194 behind q20_modem_allow=ims) and the
// fork's own network knowledge fills in the radio technology. While the modem's IMS stack is off
// (the default; the official tool enables it with IMSS writes) the state reads NOT_REGISTERED and
// the voice service reads disabled — the honest answer, not a fabricated one.
//
// Host tests: Q20_IMS_LISTEN_PATH names a filesystem path; the server then listens on a unix
// socket there instead of the reserved namespace (test_ril.py speaks the protocol to it).

#ifndef Q20_IMS_H
#define Q20_IMS_H

// Starts the server and the poller threads. Never fails loudly: without ims in the kernel boot
// word the poller keeps quiet, and without the socket the server logs once and stands down.
void q20_ims_start(void);

// The radio went ready (ready != 0) or away (ready == 0): the server tells its clients.
void q20_ims_on_radio(int ready);

// The network state changed (the poller thread of q20-ril.c calls this): reg and ps_reg are RIL
// registration states, rat a RIL_RadioTechnology, carried to clients as the registration's tech.
void q20_ims_on_network(int reg, int ps_reg, int rat);

// Gives the IMSA client back (shutdown); the poller stands down.
void q20_ims_stop(void);

#endif
