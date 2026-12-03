#!/bin/bash
# 双击这个文件启动 DingDing 打卡 App
# 顶部菜单栏会出现 🏢 图标
# 关闭终端或 Cmd+Q 可退出

cd "$(dirname "$0")"
/opt/anaconda3/bin/python dingding_app.py
