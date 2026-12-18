#!/bin/bash
# Build and run the host logic test of gralloc.q20ion (test_gralloc.c).
# The ION backend is the ionmock.c library wired in with --wrap at link time.
# -D__i386__ only satisfies the "32-bit ABI only" guard of q20_ion.h; every
# translation unit of the test (mock included) is compiled with it, so the ioctl
# encodings agree between them.
set -e
cd "$(dirname "$0")"
HERE=$(pwd)

INC="-I$HERE/.. -I$HERE/shim -I/home/builder/android/hardware/libhardware/include -I/home/builder/android/system/core/include -I/home/builder/android/system/core/libcutils/include"

CXX=g++
CC=gcc
echo "-- compile gralloc host logic test"
$CXX -D__i386__ -std=gnu++17 -O0 -g -Wall $INC -c test_gralloc.c -o test_gralloc.o
$CC  -D__i386__ -O0 -g -Wall $INC -c stubs.c  -o stubs.o
$CC  -D__i386__ -O0 -g -Wall -c ionmock.c -o ionmock.o
echo "-- link"
$CXX -o gralloc_hosttest test_gralloc.o stubs.o ionmock.o \
     -Wl,--wrap=open -Wl,--wrap=ioctl -Wl,--wrap=mmap -ldl -lpthread
echo "-- run"
./gralloc_hosttest
rc=$?
echo "-- done (exit $rc)"
exit $rc