#!/bin/bash
# Local (Windows) loop: push code to mac, build+screenshot, pull PNGs into ./shots
cd "$(dirname "$0")/.."
tar czf - OurSongs OurSongsUITests project.yml scripts | ssh mac 'cd ~/work/ourplaylist/ourplaylist && rm -rf OurSongs OurSongsUITests && tar xzf - && ONLY='"$1"' bash scripts/shots.sh'
rm -f shots/*.png
ssh mac 'cd /tmp/shots && tar czf - *.png 2>/dev/null' | tar xzf - -C shots 2>/dev/null
ls shots
