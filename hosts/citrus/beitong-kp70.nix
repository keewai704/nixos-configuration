{ pkgs, ... }:
let
  xinputLock = pkgs.writers.writePython3 "beitong-kp70-xinput-lock" { } ''
    import ctypes
    import fcntl
    import os
    import struct
    import sys

    USBDEVFS_CONTROL = 0xC0185500


    def control(fd, request_type, request, value, index, length):
        buf = ctypes.create_string_buffer(length)
        arg = struct.pack(
            "BBHHHI4xQ", request_type, request, value, index, length, 100,
            ctypes.addressof(buf),
        )
        fcntl.ioctl(fd, USBDEVFS_CONTROL, arg)


    fd = os.open(sys.argv[1], os.O_RDWR)
    control(fd, 0x80, 0x06, 0x03EE, 0x0000, 0x12)
    control(fd, 0xC0, 0xEE, 0x0000, 0x0004, 0x28)
  '';
in
{
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="20bc", ATTR{idProduct}=="5160", RUN+="${xinputLock} $env{DEVNAME}"
  '';
}
