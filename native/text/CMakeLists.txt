# Builds libpocketfolio_text: HarfBuzz without the parts that the app never uses, and the small interface in
# pocketfolio_text.h.
cmake_minimum_required(VERSION 3.18)
project(pocketfolio_text LANGUAGES CXX)

include(${CMAKE_CURRENT_SOURCE_DIR}/../sources.cmake)

get_source(harfbuzz 14.4.0 https://codeload.github.com/harfbuzz/harfbuzz/tar.gz/refs/tags/14.4.0
           46dc4f3b6aefc4d8256b10017186f5ebe50ea086714ab8948cdac4695a7a80a8)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_VISIBILITY_PRESET hidden)
set(CMAKE_VISIBILITY_INLINES_HIDDEN ON)

add_library(pocketfolio_text SHARED pocketfolio_text.cpp ${harfbuzz_DIR}/src/harfbuzz.cc)
target_include_directories(pocketfolio_text PRIVATE ${harfbuzz_DIR}/src)
target_compile_definitions(pocketfolio_text PRIVATE HB_TINY)
if(MSVC)
  target_compile_options(pocketfolio_text PRIVATE /utf-8 /w /bigobj /Gy)
else()
  target_compile_options(pocketfolio_text PRIVATE -Os -w -fno-exceptions -fno-rtti -fno-threadsafe-statics
    -ffunction-sections -fdata-sections)
  target_link_options(pocketfolio_text PRIVATE -Wl,--gc-sections -Wl,--strip-all)
endif()
if(ANDROID)
  # Android 15 and later may use memory pages of 16 KB.
  target_link_options(pocketfolio_text PRIVATE -Wl,-z,max-page-size=16384)
endif()
