cmake_minimum_required(VERSION 3.21)
project(CardioSysQt LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 REQUIRED COMPONENTS Widgets)
qt_standard_project_setup()

qt_add_executable(CardioSysQt WIN32 main.cpp)
target_link_libraries(CardioSysQt PRIVATE Qt6::Widgets)
if(MSVC)
  target_compile_options(CardioSysQt PRIVATE /utf-8 /W3)
endif()
