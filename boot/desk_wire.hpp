#pragma once
#include <cstdint>
constexpr int shutdownCode=80,openDeskCode=81,restartCode=82,repairCode=83;
constexpr int deskWidth=1280,deskHeight=800;
constexpr unsigned deskBytes=deskWidth*deskHeight*4;
enum class Op:int {open,close,paint,move,reset,ready,text,repair,check,usb,result,done,consumed};
struct Message {
    Op op;
    int x=0,y=0,buttons=0,wheel=0;
};
