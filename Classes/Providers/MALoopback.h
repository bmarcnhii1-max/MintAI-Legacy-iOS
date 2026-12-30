#pragma once
#include <stdint.h>
typedef int (*MAQueryHandler)(const char *query, void *context);
// Own the returned listener. All traffic is restricted to IPv4 loopback.
int MAListenLocal(uint16_t *port);
int MAWaitForCallback(int fd,uint16_t port,double seconds,MAQueryHandler acceptQuery,void *context);
int MAWaitForYozoraProbe(int fd,uint16_t port,double seconds,const char *state);
