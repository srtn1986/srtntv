#!/bin/bash
cd "$(dirname "$0")"
for py in /opt/homebrew/bin/python3 /usr/local/bin/python3 /Library/Frameworks/Python.framework/Versions/Current/bin/python3 python3; do
  if command -v "$py" >/dev/null 2>&1 && "$py" -c "import tkinter" 2>/dev/null; then exec "$py" srtntv_mac.py; fi
done
echo "Tkinter destekli Python3 bulunamadi. Kurulum: brew install python-tk"; read -r
