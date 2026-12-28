// Only datagrams from the current login. No commands, paths or shell payloads.
#include "ClauraWire.h"
#include <sys/file.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <fcntl.h>
#include <unistd.h>
#include <stdio.h>
#include <string.h>

static int address(const char *dir,struct sockaddr_un *a) {
    struct stat st;
    if(lstat(dir,&st)||!S_ISDIR(st.st_mode)||st.st_uid!=geteuid()||(st.st_mode&077)) return -1;
    memset(a,0,sizeof(*a));
    a->sun_family=AF_UNIX;
    a->sun_len=sizeof(*a);
    int n=snprintf(a->sun_path,sizeof(a->sun_path),"%s/audio.sock",dir);
    return n>0 && n<(int)sizeof(a->sun_path)?0:-1;
}
int cl_open(const char *dir) {
    struct sockaddr_un a;
    mkdir(dir,0700);
    if(address(dir,&a)) return -1;
    int lock=open(dir,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
    if(lock<0) return -1;
    if(flock(lock,LOCK_EX|LOCK_NB)){ close(lock);return -1; }
    int fd=socket(AF_UNIX,SOCK_DGRAM,0);
    if(fd<0){ close(lock);return -1; }
    fcntl(fd,F_SETFD,FD_CLOEXEC);
    unlink(a.sun_path);
    if(bind(fd,(void*)&a,sizeof(a))){close(fd);close(lock);return -1;}
    // The returned opaque handle owns both the socket and the election lock.
    if(lock>32767||fd>65535){close(fd);close(lock);return -1;}
    return (lock<<16)|fd;
}
int cl_send(const char *dir,const char *data,int size) {
    struct sockaddr_un a;
    if(address(dir,&a)) return -1;
    int fd=socket(AF_UNIX,SOCK_DGRAM,0);
    if(fd<0) return -1;
    int result=(int)sendto(fd,data,size,MSG_DONTWAIT,(void*)&a,sizeof(a));
    close(fd);return result;
}
int cl_receive(int handle,char *data,int capacity) {
    return (int)recv(handle&65535,data,capacity,MSG_DONTWAIT);
}
void cl_close(int handle) {
    struct sockaddr_un a;
    int fd=handle&65535;
    socklen_t length=sizeof(a);
    if(!getsockname(fd,(void*)&a,&length)) unlink(a.sun_path);
    close(fd);
    close(handle>>16);
}
