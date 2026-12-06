#!/bin/bash
sleep 3
/usr/bin/ryzenadj --stapm-limit=5000 -a 5000 --fast-limit=15000 --slow-limit=7000 --apu-slow-limit=15000 --tctl-temp=70 --apu-skin-temp=70
