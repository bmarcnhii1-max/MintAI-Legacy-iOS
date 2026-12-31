/* SPDX-License-Identifier: GPL-3.0-only */
#include "Probe.h"
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <sys/socket.h>
#include <sys/select.h>
#include <netinet/in.h>
#include <sys/time.h>
#include <time.h>
#include <errno.h>
int YCProbeRequest(const char *request,const char *token) {
 if(!request||!token||strlen(token)!=32||strspn(token,"0123456789abcdef")!=32)return 0;
 char line[128];
 for(int i=1;i<=2;i++){
  snprintf(line,sizeof(line),"GET /%s/%s HTTP/1.1\r\n",i==1?"start":"done",token);
  if(!strncmp(request,line,strlen(line)))return i;
 }
 return 0;
}
int YCProbeOpen(uint16_t *port) {
 if(!port)return -1;
 int fd=socket(AF_INET,SOCK_STREAM,0);
 if(fd<0)return -1;
 struct sockaddr_in a;memset(&a,0,sizeof(a));a.sin_family=AF_INET;a.sin_addr.s_addr=htonl(INADDR_LOOPBACK);
#ifdef __APPLE__
 a.sin_len=sizeof(a);
#endif
 socklen_t len=sizeof(a);
 if(bind(fd,(struct sockaddr*)&a,sizeof(a))||getsockname(fd,(struct sockaddr*)&a,&len)||listen(fd,2)){close(fd);return -1;}
 *port=ntohs(a.sin_port);return fd;
}
int YCProbeRun(int fd,const char *token){
 if(fd<0)return 0;
 if(fd>=FD_SETSIZE||!token||strlen(token)!=32){close(fd);return 0;}
 int start=0,passed=0;
 time_t deadline=time(NULL)+15;
 while(time(NULL)<deadline&&!passed){
  fd_set fds;FD_ZERO(&fds);FD_SET(fd,&fds);struct timeval timeout={1,0};
  int r=select(fd+1,&fds,NULL,NULL,&timeout);if(r<0&&errno==EINTR)continue;if(r<=0){if(r<0)break;continue;}
  int peer=accept(fd,NULL,NULL);if(peer<0)continue;
#ifdef SO_NOSIGPIPE
  int on=1;setsockopt(peer,SOL_SOCKET,SO_NOSIGPIPE,&on,sizeof(on));
#endif
  struct timeval brief={1,0};setsockopt(peer,SOL_SOCKET,SO_RCVTIMEO,&brief,sizeof(brief));setsockopt(peer,SOL_SOCKET,SO_SNDTIMEO,&brief,sizeof(brief));
  char request[1024]={0};size_t used=0;
  while(used<sizeof(request)-1&&time(NULL)<deadline){
   ssize_t n=recv(peer,request+used,sizeof(request)-1-used,0);if(n<=0)break;used+=(size_t)n;request[used]=0;if(strstr(request,"\r\n"))break;
  }
  int kind=YCProbeRequest(request,token);char response[512];
  if(kind==1){start=1;snprintf(response,sizeof(response),"HTTP/1.1 302 Found\r\nLocation: /done/%s\r\nContent-Length: 0\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n",token);}
  else if(kind==2&&start){snprintf(response,sizeof(response),"HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Security-Policy: default-src 'none'\r\nContent-Length: 7\r\nCache-Control: no-store\r\nConnection: close\r\n\r\nTEST OK");passed=1;}
  else snprintf(response,sizeof(response),"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
  size_t sent=0,n=strlen(response);while(sent<n){
#ifdef MSG_NOSIGNAL
   ssize_t wrote=send(peer,response+sent,n-sent,MSG_NOSIGNAL);
#else
   ssize_t wrote=send(peer,response+sent,n-sent,0);
#endif
   if(wrote<=0)break;
   sent+=(size_t)wrote;
  }
  close(peer);
 }
 close(fd);return passed;
}
