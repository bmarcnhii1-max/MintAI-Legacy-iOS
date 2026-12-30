// MintAI OAuth fork • GPL-3.0
#include "MALoopback.h"
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <fcntl.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <unistd.h>
static double now(void){struct timeval t;gettimeofday(&t,0);return t.tv_sec+t.tv_usec/1e6;}
static int readable(int fd,double end){for(;;){double d=end-now();if(d<=0||fd<0||fd>=FD_SETSIZE)return 0;struct timeval t={(long)d,(long)((d-(long)d)*1e6)};fd_set f;FD_ZERO(&f);FD_SET(fd,&f);int r=select(fd+1,&f,0,0,&t);if(r<0&&errno==EINTR)continue;return r>0;}}
int MAListenLocal(uint16_t *port){int s=socket(AF_INET,SOCK_STREAM,0);if(s<0)return -1;struct sockaddr_in a;memset(&a,0,sizeof a);
#ifdef __APPLE__
a.sin_len=sizeof a;
#endif
a.sin_family=AF_INET;a.sin_addr.s_addr=htonl(INADDR_LOOPBACK);socklen_t n=sizeof a;if(s>=FD_SETSIZE||bind(s,(struct sockaddr*)&a,n)||listen(s,4)||getsockname(s,(struct sockaddr*)&a,&n)){close(s);return -1;}*port=ntohs(a.sin_port);return s;}
int MAWaitForCallback(int fd,uint16_t port,double seconds,MAQueryHandler acceptQuery,void *ctx){
 double end=now()+seconds;char expected[40];snprintf(expected,sizeof expected,"127.0.0.1:%u",port);
 while(readable(fd,end)){int c=accept(fd,NULL,NULL);if(c<0){if(errno==EINTR)continue;return 0;}
#ifdef SO_NOSIGPIPE
 int one=1;setsockopt(c,SOL_SOCKET,SO_NOSIGPIPE,&one,sizeof one);
#endif
 char b[8193];size_t n=0;int ok=0;double clientEnd=now()+1.5;if(clientEnd>end)clientEnd=end;
 b[0]=0;while(n<sizeof(b)-1&&readable(c,clientEnd)){ssize_t x=recv(c,b+n,sizeof(b)-1-n,0);if(x<=0||memchr(b+n,0,(size_t)x))break;n+=(size_t)x;b[n]=0;if(strstr(b,"\r\n\r\n"))break;}
 const char prefix[]="GET /auth/callback?";char *e=strstr(b,"\r\n"),*all=strstr(b,"\r\n\r\n");
 if(e&&all&&!strncmp(b,prefix,sizeof(prefix)-1)){*e=0;char *query=b+sizeof(prefix)-1,*v=strchr(query,' ');if(v&&v!=query&&(!strcmp(v," HTTP/1.1")||!strcmp(v," HTTP/1.0"))){*v=0;int hosts=0,match=0;
 for(char *p=e+2;p<all;){char *q=strstr(p,"\r\n");if(!q)break;*q=0;if(!strncasecmp(p,"Host:",5)){char *h=p+5;while(*h==' '||*h=='\t')++h;hosts++;match=!strcmp(h,expected);}p=q+2;}
 if(hosts==1&&match)ok=acceptQuery(query,ctx);}}
 const char *reply=ok?"HTTP/1.1 200 OK\r\n":"HTTP/1.1 400 Bad Request\r\n";const char *body=ok?"Return to MintAI OAuth.":"Invalid sign-in callback.";char out[420];int len=snprintf(out,sizeof out,"%sConnection: close\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nContent-Type: text/plain\r\nContent-Length: %zu\r\n\r\n%s",reply,strlen(body),body);
#ifdef MSG_NOSIGNAL
 send(c,out,(size_t)len,MSG_NOSIGNAL);
#else
 send(c,out,(size_t)len,0);
#endif
 close(c);if(ok)return 1;
 }return 0;}
