cmake_minimum_required(VERSION 3.22)
project(rimejni LANGUAGES CXX)

set(RIME "${CMAKE_CURRENT_SOURCE_DIR}/../../../../vendor/librime")
set(RIME_LIBS "${RIME}/lib/${ANDROID_ABI}")
foreach(lib rime opencc marisa leveldb yaml-cpp)
  if(NOT EXISTS "${RIME_LIBS}/lib${lib}.a" OR NOT EXISTS "${RIME}/include/rime_api.h")
    message(FATAL_ERROR "librime is not built for ${ANDROID_ABI}: run android/scripts/build-librime.sh")
  endif()
endforeach()

add_library(rimejni SHARED rime_jni.cpp)
target_include_directories(rimejni PRIVATE "${RIME}/include")
target_compile_features(rimejni PRIVATE cxx_std_17)
set_target_properties(rimejni PROPERTIES CXX_VISIBILITY_PRESET hidden)
target_link_libraries(rimejni PRIVATE
  # librime registers its modules and components from static code: keep every object.
  -Wl,--whole-archive "${RIME_LIBS}/librime.a" -Wl,--no-whole-archive
  "${RIME_LIBS}/libopencc.a"
  "${RIME_LIBS}/libmarisa.a"
  "${RIME_LIBS}/libleveldb.a"
  "${RIME_LIBS}/libyaml-cpp.a")
# Android packed relocations (read by the loader since API 23; minSdk is 26).
target_link_options(rimejni PRIVATE -Wl,--exclude-libs,ALL -Wl,-z,max-page-size=16384 -Wl,--pack-dyn-relocs=android)
