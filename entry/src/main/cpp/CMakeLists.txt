cmake_minimum_required(VERSION 3.13)
project(rokbot_native)

set(NATIVERENDER_ROOT_PATH ${CMAKE_CURRENT_SOURCE_DIR})
set(CMAKE_CXX_STANDARD 17)

include_directories(${NATIVERENDER_ROOT_PATH})

add_library(rokbot_native SHARED napi_init.cpp)
set_target_properties(rokbot_native PROPERTIES BUILD_RPATH "$ORIGIN" INSTALL_RPATH "$ORIGIN" BUILD_WITH_INSTALL_RPATH TRUE)
target_link_libraries(rokbot_native PRIVATE libace_napi.z.so libhilog_ndk.z.so)
set(ROK_TAILCAT_SO "${CMAKE_CURRENT_SOURCE_DIR}/../../../libs/${OHOS_ARCH}/libRokTailcat.so")
if(EXISTS "${ROK_TAILCAT_SO}")
    target_link_libraries(rokbot_native PRIVATE "-Wl,--push-state,--no-as-needed" "${ROK_TAILCAT_SO}" "-Wl,--pop-state")
endif()
