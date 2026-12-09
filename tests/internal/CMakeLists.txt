find_package(Qt6 REQUIRED COMPONENTS Core DBus Qml Test)

add_executable(internal-unit
    test_internal_backends.cpp
    "${CMAKE_SOURCE_DIR}/plugin/src/Hornero/Internal/systemtelemetry.cpp"
    "${CMAKE_SOURCE_DIR}/plugin/src/Hornero/Internal/networkmanagerbackend.cpp"
)
target_include_directories(internal-unit PRIVATE "${CMAKE_SOURCE_DIR}/plugin/src/Hornero/Internal")
set_target_properties(internal-unit PROPERTIES AUTOMOC ON)
target_link_libraries(internal-unit PRIVATE Qt6::Core Qt6::DBus Qt6::Qml Qt6::Test)
add_test(NAME internal-unit COMMAND internal-unit)
set_tests_properties(internal-unit PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
