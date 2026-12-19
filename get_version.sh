#!/bin/sh
grep -oPm1 "version:\s*'\K[^']+" "$(dirname "$0")/meson.build"
