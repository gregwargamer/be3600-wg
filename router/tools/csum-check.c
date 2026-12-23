// SPDX-License-Identifier: GPL-2.0
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <stdlib.h>
#include <time.h>
typedef uint8_t u8;typedef uint16_t u16;typedef uint32_t u32;typedef uint64_t u64;
#define CONFIG_ARM64
#define get_unaligned(p) ({u64 _t;memcpy(&_t,p,8);_t;})
/* build: sed -n "/^static inline u16 wg_fast_csum/,/^}/p" src/fastcsum.h > csx.h */
#include "csx.h"
static u16 ref(const u8*p,unsigned n){u64 s=0;for(unsigned i=0;i<n;i++)s+=(u32)p[i]<<(8*(i&1));while(s>>16)s=(s>>16)+(s&0xffff);return s;}
static u32 gen(const u8*b,int len){unsigned long r=0;const u8*e=b+(len&~3);unsigned c=0;u32 res=0;do{u32 w=*(u32*)b;b+=4;res+=c;res+=w;c=(w>res);asm volatile("":"+r"(res));}while(b<e);return res+c+r;}
static double now(){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec*1e9+t.tv_nsec;}
int main(){static u8 b[4096];long bad=0,n=0;for(int r=0;r<60;r++){for(int i=0;i<4096;i++)b[i]=r<3?0xff*(r&1):rand();for(int o=0;o<4;o++)for(int l=0;l<1600;l++){n++;bad+=wg_fast_csum(b+o,l)!=ref(b+o,l);}}
printf("csum: %ld cases, %ld wrong\n",n,bad);volatile u32 z;double a=now();for(int i=0;i<20000;i++)z=gen(b,1400);double m=now();for(int i=0;i<20000;i++)z=wg_fast_csum(b,1400);double e=now();printf("1400 bytes: generic %.0f, new %.0f cycles\n",(m-a)/20000*1.1,(e-m)/20000*1.1);return bad!=0;}
