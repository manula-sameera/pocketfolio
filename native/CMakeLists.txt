# Builds the app's own native libraries.
cmake_minimum_required(VERSION 3.18)
project(pocketfolio_native LANGUAGES C CXX)

add_subdirectory(ocr)
add_subdirectory(text)
