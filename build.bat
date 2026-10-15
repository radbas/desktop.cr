@echo off

if not exist build mkdir build
crystal build --release --link-flags "/SUBSYSTEM:WINDOWS" src\main.cr -o build\
