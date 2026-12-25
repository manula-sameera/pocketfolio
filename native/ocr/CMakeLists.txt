# Builds libpocketfolio_ocr: Tesseract, the parts of Leptonica that it needs, and the small interface in pocketfolio_ocr.h.
#
# The sources are downloaded once, at exact versions, and checked against their hashes. Tesseract's own build file is not
# used because it needs extra packages on Android and builds tools that the app does not have.
cmake_minimum_required(VERSION 3.18)
project(pocketfolio_ocr LANGUAGES C CXX)

set(SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/.sources)

function(get_source name version url hash)
  set(target ${SOURCES}/${name}-${version})
  # Android builds for several processors at the same time.
  file(MAKE_DIRECTORY ${SOURCES})
  file(LOCK ${SOURCES}/lock GUARD FUNCTION TIMEOUT 600)
  if(NOT EXISTS ${target}/.ready)
    message(STATUS "Downloading ${name} ${version}")
    file(DOWNLOAD ${url} ${SOURCES}/${name}.tar.gz EXPECTED_HASH SHA256=${hash} TLS_VERIFY ON)
    file(ARCHIVE_EXTRACT INPUT ${SOURCES}/${name}.tar.gz DESTINATION ${SOURCES})
    file(REMOVE ${SOURCES}/${name}.tar.gz)
    file(TOUCH ${target}/.ready)
  endif()
  set(${name}_DIR ${target} PARENT_SCOPE)
endfunction()

get_source(tesseract 5.5.6 https://codeload.github.com/tesseract-ocr/tesseract/tar.gz/refs/tags/5.5.6
           0344a7f4dee60cb59aa3898537db71e704657e7ed5d1ab3d4abf21f15c8a6cdd)
get_source(leptonica 1.87.0 https://codeload.github.com/DanBloomberg/leptonica/tar.gz/refs/tags/1.87.0
           fa2b40c5caea96d1bb93a97486262aed8731b69ce25a84a6bf5d25323e33f631)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(CMAKE_C_VISIBILITY_PRESET hidden)
set(CMAKE_CXX_VISIBILITY_PRESET hidden)
set(CMAKE_VISIBILITY_INLINES_HIDDEN ON)
if(NOT MSVC)
  # Lets the linker leave out everything that is never called. Text recognition is slow without optimisation,
  # so this library is optimised in debug builds too.
  add_compile_options(-O2 -ffunction-sections -fdata-sections -w)
else()
  add_compile_options(/utf-8 /w /MP /Gy)
  # Flutter's runner turns these on, but Tesseract calls the plain versions of Windows functions.
  remove_definitions(-DUNICODE -D_UNICODE)
  add_compile_definitions(_CRT_SECURE_NO_WARNINGS _CRT_NONSTDC_NO_DEPRECATE _USE_MATH_DEFINES NOMINMAX)
endif()

set(GENERATED ${CMAKE_CURRENT_BINARY_DIR}/generated)

# Leptonica. Images come from the app as plain pixels, so no image file formats are needed.
file(WRITE ${GENERATED}/leptonica/endianness.h "#define L_LITTLE_ENDIAN\n")
file(GLOB LEPTONICA_FILES ${leptonica_DIR}/src/*.c)
add_library(pf_leptonica STATIC ${LEPTONICA_FILES})
target_include_directories(pf_leptonica PUBLIC ${leptonica_DIR}/src ${GENERATED}/leptonica)
target_compile_definitions(pf_leptonica PUBLIC
  HAVE_LIBJPEG=0 HAVE_LIBTIFF=0 HAVE_LIBPNG=0 HAVE_LIBZ=0 HAVE_LIBGIF=0 HAVE_LIBUNGIF=0 HAVE_LIBWEBP=0
  HAVE_LIBWEBP_ANIM=0 HAVE_LIBJP2K=0 NO_CONSOLE_IO)

# Tesseract includes Leptonica's headers as <allheaders.h> or <leptonica/allheaders.h>, so both must work.
file(GLOB LEPTONICA_HEADERS ${leptonica_DIR}/src/*.h)
file(COPY ${LEPTONICA_HEADERS} ${GENERATED}/leptonica/endianness.h DESTINATION ${GENERATED}/include/leptonica)

# Tesseract, with its neural engine only.
set(GENERIC_MAJOR_VERSION 5)
set(GENERIC_MINOR_VERSION 5)
set(GENERIC_MICRO_VERSION 6)
set(PACKAGE_VERSION 5.5.6)
configure_file(${tesseract_DIR}/include/tesseract/version.h.in ${GENERATED}/include/tesseract/version.h @ONLY)
include(${tesseract_DIR}/cmake/SourceLists.cmake)
set(TESSERACT_FILES ${TESSERACT_SRC_CORE})
list(REMOVE_ITEM TESSERACT_FILES ${TESSERACT_SRC_LEGACY})
list(APPEND TESSERACT_FILES ${TESSERACT_SRC_ARCH})
set(TESSERACT_DEFINITIONS CMAKE_BUILD GRAPHICS_DISABLED DISABLED_LEGACY_ENGINE FAST_FLOAT)

# Faster versions of the inner loops. Each file is built for its own processor type and chosen when the app runs.
function(fast_files flags)
  list(TRANSFORM ARGN PREPEND ${tesseract_DIR}/)
  set_source_files_properties(${ARGN} PROPERTIES COMPILE_FLAGS "${flags}")
endfunction()
if(CMAKE_SYSTEM_PROCESSOR MATCHES "^(x86_64|AMD64|amd64)$")
  list(APPEND TESSERACT_DEFINITIONS HAVE_SSE4_1 HAVE_AVX HAVE_AVX2 HAVE_FMA)
  list(APPEND TESSERACT_FILES src/arch/dotproductsse.cpp src/arch/intsimdmatrixsse.cpp src/arch/dotproductavx.cpp
    src/arch/functionsavx2.cpp src/arch/intsimdmatrixavx2.cpp src/arch/dotproductfma.cpp)
  if(MSVC)
    fast_files("-D__SSE4_1__" src/arch/dotproductsse.cpp src/arch/intsimdmatrixsse.cpp)
    fast_files("/arch:AVX" src/arch/dotproductavx.cpp)
    fast_files("/arch:AVX2" src/arch/functionsavx2.cpp src/arch/intsimdmatrixavx2.cpp)
    fast_files("/arch:AVX2 -D__FMA__" src/arch/dotproductfma.cpp)
  else()
    fast_files("-msse4.1" src/arch/dotproductsse.cpp src/arch/intsimdmatrixsse.cpp)
    fast_files("-mavx" src/arch/dotproductavx.cpp)
    fast_files("-mavx2" src/arch/functionsavx2.cpp src/arch/intsimdmatrixavx2.cpp)
    fast_files("-mfma" src/arch/dotproductfma.cpp)
  endif()
elseif(CMAKE_SYSTEM_PROCESSOR MATCHES "^(aarch64|arm64|ARM64|arm.*)$")
  list(APPEND TESSERACT_DEFINITIONS HAVE_NEON HAVE_GETAUXVAL)
  list(APPEND TESSERACT_FILES src/arch/dotproductneon.cpp src/arch/functionsneon.cpp src/arch/intsimdmatrixi8mm.cpp
    src/arch/intsimdmatrixneon.cpp)
endif()
if(MSVC)
  fast_files("/fp:fast" src/arch/dotproduct.cpp)
else()
  fast_files("-O3 -ffast-math" src/arch/dotproduct.cpp)
endif()

list(TRANSFORM TESSERACT_FILES PREPEND ${tesseract_DIR}/)
add_library(pocketfolio_ocr SHARED pocketfolio_ocr.cpp ${TESSERACT_FILES})
target_compile_definitions(pocketfolio_ocr PRIVATE ${TESSERACT_DEFINITIONS} PF_OCR_BUILD)
target_include_directories(pocketfolio_ocr PRIVATE ${GENERATED}/include ${tesseract_DIR}/include ${tesseract_DIR}/src)
foreach(folder arch ccmain ccstruct ccutil classify cutil dict lstm textord viewer wordrec training)
  target_include_directories(pocketfolio_ocr PRIVATE ${tesseract_DIR}/src/${folder})
endforeach()
target_link_libraries(pocketfolio_ocr PRIVATE pf_leptonica)
if(WIN32)
  target_link_libraries(pocketfolio_ocr PRIVATE ws2_32 user32 gdi32)
elseif(ANDROID)
  # Android 15 and later may use memory pages of 16 KB.
  target_link_options(pocketfolio_ocr PRIVATE -Wl,--gc-sections -Wl,--exclude-libs,ALL -Wl,-z,max-page-size=16384)
  target_link_libraries(pocketfolio_ocr PRIVATE m log)
else()
  find_package(Threads REQUIRED)
  target_link_options(pocketfolio_ocr PRIVATE -Wl,--gc-sections -Wl,--exclude-libs,ALL -Wl,--strip-all)
  target_link_libraries(pocketfolio_ocr PRIVATE m Threads::Threads)
endif()
