/* SPDX-License-Identifier: GPL-3.0-only */
#include "Probe.h"
#include <assert.h>
#include <pthread.h>
#include <string.h>
#include <stdio.h>
#include <unistd.h>
#include <sys/socket.h>
#include <netinet/in.h>
static const char *token="0123456789abcdef0123456789abcdef";
static int done,listener;
static void *worker(void *unused){(void)unused;done=YCProbeRun(listener,token);return NULL;}
static void get(uint16_t port,const char *path,const char *response){
 int fd=socket(AF_INET,SOCK_STREAM,0);assert(fd>=0);
 struct sockaddr_in a={0};a.sin_family=AF_INET;a.sin_port=htons(port);a.sin_addr.s_addr=htonl(INADDR_LOOPBACK);assert(!connect(fd,(struct sockaddr*)&a,sizeof(a)));
 char q[256],b[512]={0};snprintf(q,sizeof(q),"GET %s HTTP/1.1\r\nHost: localhost\r\n\r\n",path);
 assert(send(fd,q,strlen(q),0)==(ssize_t)strlen(q));size_t used=0;ssize_t n;
 while(used<sizeof(b)-1&&(n=recv(fd,b+used,sizeof(b)-1-used,0))>0)used+=(size_t)n;
 assert(strstr(b,response));close(fd);
}
int main(void){
 assert(YCProbeRequest("GET /start/0123456789abcdef0123456789abcdef HTTP/1.1\r\n",token)==1);
 assert(YCProbeRequest("GET /done/0123456789abcdef0123456789abcdef HTTP/1.1\r\n",token)==2);
 assert(YCProbeRequest("POST /start/0123456789abcdef0123456789abcdef HTTP/1.1\r\n",token)==0);
 assert(YCProbeRequest("GET /start/0123456789abcdef0123456789abcdee HTTP/1.1\r\n",token)==0);
 assert(YCProbeRequest("GET /start/0123456789abcdef0123456789abcdef?x HTTP/1.1\r\n",token)==0);
 assert(YCProbeRequest("GET / HTTP/1.1\r\n",token)==0);
 uint16_t port=0;listener=YCProbeOpen(&port);assert(listener>=0&&port);
 pthread_t t;assert(!pthread_create(&t,NULL,worker,NULL));
 get(port,"/done/0123456789abcdef0123456789abcdef","404 Not Found");
 get(port,"/start/bad","404 Not Found");
 get(port,"/start/0123456789abcdef0123456789abcdef","302 Found");
 get(port,"/done/0123456789abcdef0123456789abcdef","TEST OK");
 assert(!pthread_join(t,NULL));assert(done);
}
