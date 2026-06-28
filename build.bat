@echo off

crystal build --release --link-flags "/SUBSYSTEM:WINDOWS" src\main.cr -o build\
