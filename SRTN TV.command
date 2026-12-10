#!/bin/bash
cd "$(dirname "$0")"
# Homebrew Python (yeni Tk) varsa onu kullan; sistemdeki Tk 8.5 pencereyi bos ciziyor
if [ -x /opt/homebrew/bin/python3 ]; then
  /opt/homebrew/bin/python3 srtntv_mac.py
else
  python3 srtntv_mac.py
fi
