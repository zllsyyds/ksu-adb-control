// SPDX-FileCopyrightText: 2026 zllsyyds
// SPDX-License-Identifier: MIT
/* 底层连接事件。从内核消息、文件变化和设备节点获取提醒。文件描述符是程序访问这些来源的编号；poll 等待变化期间无需持续读文件。修改源码需要重新编译才会生效。 */
// WebUI and automatic watcher. Listen for kernel notifications, never write settings.
// Build: <NDK target>-clang -Oz -fPIE -pie -Wl,-z,max-page-size=16384 -s cable-event.c -o cable-event-<arch>
#include <sys/socket.h>
#include <linux/netlink.h>
#include <unistd.h>
#include <poll.h>
#include <time.h>
#include <string.h>
#include <errno.h>
#include <stdio.h>
#include <sys/inotify.h>
#include <fcntl.h>
#include <stdlib.h>

// 读取单调时钟。用户手动调整日期时，计算两次事件间隔仍然可靠。
static long long ms(void){
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC,&t);
    return (long long)t.tv_sec*1000+t.tv_nsec/1000000;
}
// 内核会报告多种硬件变化。这里只筛选与连接有关的消息，减少无用唤醒。
static int relevant(const char *data,size_t len){
    int power=0, port=0;
    for(size_t pos=0;pos<len;){
        const char *p=data+pos;
        size_t n=strnlen(p,len-pos);
        if(n>=len-pos) break;
        pos+=n+1;
        if(!strcmp(p,"SUBSYSTEM=android_usb") || !strcmp(p,"SUBSYSTEM=typec") ||
           !strcmp(p,"SUBSYSTEM=udc") || !strcmp(p,"SUBSYSTEM=extcon") ||
           !strncmp(p,"USB_STATE=",10))return 1;
        if(!strcmp(p,"SUBSYSTEM=power_supply")) power=1;
        if(!strncmp(p,"POWER_SUPPLY_NAME=",18) &&
           (strstr(p+18,"usb") || strstr(p+18,"pc_port") || strstr(p+18,"typec") || strstr(p+18,"otg")))port=1;
    }
    return power && port;
}
#ifndef TEST
// 在后台保持订阅，处理规则期间到达的事件也会留在管道中。
// 只传递变更类型，不把原始内核消息交给 shell。
#include <sys/prctl.h>
#include <signal.h>
// 文件变化可能来自模块自己写入的日志。只保留需要重新判断策略的变化，避免反复触发自己。
static int important(int where,int root,int state,int mod,const char *name){
    if(where==mod)return !strcmp(name,"disable") || !strcmp(name,"remove");
    if(where==state)return !strcmp(name,"connection.v1") || !strcmp(name,"manual.v1") || !strcmp(name,"force_off.v1");
    if(where!=root)return 0;
    return !strcmp(name,"config.prop") || !strcmp(name,"applist.txt") ||
           !strcmp(name,"automation.v1") || !strcmp(name,"context.v1") ||
           !strcmp(name,"calendar.v1");
}
// 当系统禁止订阅 uevent，使用 sysfs 的优先事件；不发通知的驱动定期只核对节点值。
#define MAX_NODE 8
// 从硬件状态文件开头重新读取，避免沿用上次读取后的文件位置。
static int readnode(int fd,char *dst){
    if(lseek(fd,0,SEEK_SET)<0)return -1;
    int n=read(fd,dst,63);
    if(n<=0)return -1;
    dst[n]=0;
    return 0;
}
// 将能打开的硬件节点加入等待列表。设备不提供的文件可以跳过。
static int addnodes(struct pollfd *fds,char value[][64]){
    const char *paths[]={
        "/sys/class/power_supply/usb/connected","/sys/class/power_supply/usb/online",
        "/sys/class/power_supply/pc_port/connected","/sys/class/power_supply/pc_port/online",
        "/sys/class/power_supply/usb/typec_connected","/sys/class/power_supply/usb/connected_to_source",
        "/sys/class/power_supply/usb/otg_online","/sys/class/android_usb/android0/state"
    };
    int n=0;
    for(size_t i=0;i<sizeof paths/sizeof paths[0] && n<MAX_NODE;i++){
        int f=open(paths[i],O_RDONLY|O_CLOEXEC|O_NONBLOCK);
        if(f<0)continue;
        if(readnode(f,value[n])){close(f);continue;}
        fds[n++]=(struct pollfd){f,POLLPRI,0};
    }
    return n;
}
// 同时等待文件系统与连接消息。父进程退出后，辅助程序也应该退出。
static int background(int fd,char **argv){
#ifndef UNIFIED
    if(prctl(PR_SET_PDEATHSIG,SIGTERM)<0 || getppid()!=atoi(argv[2]))return 6;
#endif
    int nf=inotify_init1(IN_CLOEXEC|IN_NONBLOCK);
    if(nf<0)return 7;
    unsigned mask=IN_CLOSE_WRITE|IN_MOVED_TO|IN_DELETE|IN_DELETE_SELF|IN_MOVE_SELF;
    int root=inotify_add_watch(nf,argv[3],mask);
    int state=inotify_add_watch(nf,argv[4],mask);
    int mod=inotify_add_watch(nf,argv[5],mask|IN_CREATE);
    if(root<0 || state<0 || mod<0)return 8;
    struct pollfd fds[2+MAX_NODE]={{fd,POLLIN,0},{nf,POLLIN,0}};
    char value[MAX_NODE][64];
    int nodes=fd<0?addnodes(fds+2,value):0;
    if(fd<0 && !nodes)return 14;
    long long sample=ms()+1500;
    long long due=0,last=0;
    unsigned pending=0;
    // One atomic write per message, sharing stdout with the settings observer.
    if(write(1,nodes?"SYSFS\n":"READY\n",6)!=6)return 18;
    for(;;){
        long long now=ms();
        if(due && now>=due){
            if((pending&2) && write(1,"CONFIG\n",7)!=7)return 18;
            if((pending&1) && write(1,"USB\n",4)!=4)return 18;
            last=now;due=0;pending=0;
        }
        long long next=due;
        if(nodes && (!next || sample<next))next=sample;
        if(poll(fds,2+nodes,next?(next<=now?0:(int)(next-now)):-1)<0){if(errno==EINTR)continue;return 9;}
        if((fds[0].revents|fds[1].revents)&(POLLERR|POLLHUP|POLLNVAL))return 10;
        if(nodes){
            int force=ms()>=sample;
            if(force)sample=ms()+1500;
            for(int j=0;j<nodes;j++){
                if(!force && !fds[j+2].revents)continue;
                if(fds[j+2].revents&(POLLNVAL|POLLHUP))return 15;
                char v[64];
                if(readnode(fds[j+2].fd,v))return 16;
                if(strcmp(v,value[j])){strcpy(value[j],v);pending|=1;}
                // 异常节点持续报错时退出，不允许 poll 空转。
                else if(fds[j+2].revents&POLLERR && !(fds[j+2].revents&POLLPRI))return 17;
            }
        }
        if(fds[1].revents&POLLIN){
            char buf[8192] __attribute__((aligned(8)));
            ssize_t n=read(nf,buf,sizeof buf);
            if(n<0 && errno!=EINTR && errno!=EAGAIN)return 11;
            for(ssize_t i=0;i<n;){
                const struct inotify_event *ev=(const void*)(buf+i);
                if(ev->mask&(IN_IGNORED|IN_MOVE_SELF|IN_DELETE_SELF|IN_Q_OVERFLOW))return 12;
                if(ev->len && important(ev->wd,root,state,mod,ev->name))pending|=2;
                i+=sizeof(*ev)+ev->len;
            }
        }
        if(fds[0].revents&POLLIN){
            struct sockaddr_nl src={0};socklen_t size=sizeof(src);char data[8192];
            ssize_t n=recvfrom(fd,data,sizeof data,0,(void*)&src,&size);
            if(n<0 && errno!=EINTR && errno!=EAGAIN)return 13;
            if(n>0 && !src.nl_pid && relevant(data,(size_t)n))pending|=1;
        }
        if(pending && !due){
            due=ms()+65;
            if(due<last+250)due=last+250;
        }
    }
}

#ifdef UNIFIED
// Build as -DUNIFIED -shared -fPIC. Main Java thread owns PR_SET_PDEATHSIG.
#include <jni.h>
// 这是 Java 和底层程序之间的入口。把 Java 字符串转换为本地路径，用完后归还内存。
JNIEXPORT jint JNICALL Java_AdbObserver_listen(JNIEnv *env,jclass cls,
        jstring data,jstring state,jstring mod){
    (void)cls;
    jstring paths[]={data,state,mod};
    char *args[6]={0};
    int rc=20;
    for(int i=0;i<3;i++){
        args[i+3]=(char*)(*env)->GetStringUTFChars(env,paths[i],NULL);
        if(!args[i+3])goto done;
    }
    int fd=socket(AF_NETLINK,SOCK_DGRAM|SOCK_CLOEXEC|SOCK_NONBLOCK,NETLINK_KOBJECT_UEVENT);
    struct sockaddr_nl addr={.nl_family=AF_NETLINK,.nl_groups=1};
    if(fd>=0 && bind(fd,(struct sockaddr*)&addr,sizeof(addr))){close(fd);fd=-1;}
    rc=background(fd,args);
done:
    for(int i=0;i<3;i++)if(args[i+3])(*env)->ReleaseStringUTFChars(env,paths[i],args[i+3]);
    return rc;
}
#else
// 独立程序从这里开始。命令行参数告诉程序由谁启动、需要观察哪些目录。
int main(int argc,char **argv){
    int bg=argc==6 && !strcmp(argv[1],"--watch");
    if(!bg && (argc!=2 || !*argv[1] || strlen(argv[1])>22 || strspn(argv[1],"0123456789")!=strlen(argv[1])))return 2;
    int fd=socket(AF_NETLINK,SOCK_DGRAM|SOCK_CLOEXEC|SOCK_NONBLOCK,NETLINK_KOBJECT_UEVENT);
    struct sockaddr_nl addr={.nl_family=AF_NETLINK,.nl_groups=1};
    if(fd>=0 && bind(fd,(struct sockaddr*)&addr,sizeof(addr))){close(fd);fd=-1;}
    if(!bg && fd<0)return 3;
    if(bg)return background(fd,argv);
    // Private cancellation token. The lifetime limit also covers a destroyed WebView.
    char file[64];
    snprintf(file,sizeof(file),"cable-%s",argv[1]);
    int flag=open(file,O_CREAT|O_EXCL|O_CLOEXEC|O_WRONLY,0600);
    if(flag<0)return 4;
    close(flag);
    int notify=inotify_init1(IN_CLOEXEC);
    if(notify<0 || inotify_add_watch(notify,file,IN_DELETE_SELF|IN_MOVE_SELF)<0){unlink(file);return 5;}
    struct pollfd fds[]={{fd,POLLIN,0},{notify,POLLIN,0}};
    long long end=ms()+30000,last=0,due=0;
    setbuf(stdout,NULL);
    puts("READY");
    for(;;){
        long long now=ms();
        if(now>=end)break;
        if(due && due<=now){puts("CHANGE");last=now;due=0;}
        int wait=(int)((due && due<end?due:end)-now);
        if(poll(fds,2,wait)<0){if(errno==EINTR)continue;break;}
        if(fds[1].revents || (fds[0].revents & (POLLERR|POLLHUP|POLLNVAL)))break;
        if(!(fds[0].revents&POLLIN))continue;
        struct sockaddr_nl from={0};socklen_t n=sizeof(from);char buf[8192];
        ssize_t len=recvfrom(fd,buf,sizeof(buf),0,(struct sockaddr*)&from,&n);
        if(len<0){if(errno==EAGAIN||errno==EINTR)continue;break;}
        if(!from.nl_pid && relevant(buf,(size_t)len) && !due){
            now=ms();due=now+65;
            if(due<last+350)due=last+350;
        }
    }
    unlink(file);
    return 0;
}
#endif
#endif
