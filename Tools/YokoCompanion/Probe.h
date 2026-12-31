/* SPDX-License-Identifier: GPL-3.0-only */
#include <stdint.h>
/* Bind an ephemeral port to IPv4 loopback; caller owns descriptor. */
int YCProbeOpen(uint16_t *port);
/* Run one bounded two-hop test. Always closes fd. Token = 32 lowercase hex. */
int YCProbeRun(int fd,const char *token);
/* Classify only exact GET request line for our nonce. */
int YCProbeRequest(const char *request,const char *token);
