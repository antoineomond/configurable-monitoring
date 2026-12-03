cmake_minimum_required(VERSION 3.18)

# Target the Pico 2 (RP2350) instead of the original Pico (RP2040)
set(PICO_BOARD pico2 CACHE STRING "Board type")

# Pull in SDK (must be before project)
include(${CMAKE_CURRENT_SOURCE_DIR}/../pico_sdk_import.cmake)
include(${CMAKE_CURRENT_SOURCE_DIR}/../pico_extras_import.cmake)

project(lora_spi_transmitter C CXX ASM)
set(CMAKE_C_STANDARD 11)
# RadioLib requires C++20
set(CMAKE_CXX_STANDARD 20)

# Initialize the SDK
pico_sdk_init()

add_compile_options(
    -Wall
    -Wno-format
    -Wno-unused-function
)

add_subdirectory("${CMAKE_CURRENT_SOURCE_DIR}/../external/RadioLib" "${CMAKE_CURRENT_BINARY_DIR}/RadioLib")

add_executable(${PROJECT_NAME}
    lora_spi_transmitter.cpp
		target_configuration.h
    "${CMAKE_CURRENT_SOURCE_DIR}/../external/RadioLib/src/hal/RPiPico/PicoHal.cpp"
    "${CMAKE_CURRENT_SOURCE_DIR}/../external/BME68x_SensorAPI/bme68x.c"
)
target_include_directories(${PROJECT_NAME} PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/../external/BME68x_SensorAPI")
target_compile_definitions(${PROJECT_NAME} PUBLIC RADIOLIB_BUILD_RPI_PICO)

# Pull in common dependencies
target_link_libraries(${PROJECT_NAME} pico_stdlib hardware_spi hardware_gpio hardware_rosc hardware_rosc_extra hardware_powman hardware_timer pico_multicore hardware_pwm RadioLib)

pico_enable_stdio_usb(${PROJECT_NAME} 0)
pico_enable_stdio_uart(${PROJECT_NAME} 0)

# Create map/bin/hex file etc.
pico_add_extra_outputs(${PROJECT_NAME})
