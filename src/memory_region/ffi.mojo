"""POSIX, for the two backings that need it.

Kept apart from the regions themselves so that a reader of `region.mojo` sees
what a region *is* rather than which integer `O_CREAT` happens to be on this
platform.
"""

import libc
from std.ffi import c_int, c_size_t
from std.os import stat
from std.sys.info import CompilationTarget

comptime PROT_READ: Int = 1
comptime PROT_WRITE: Int = 2
comptime MAP_SHARED: Int = 1
comptime MAP_FAILED: Int = -1

comptime O_RDONLY: Int = 0
comptime O_RDWR: Int = 2


def o_creat() -> Int:
    """`O_CREAT`, which is not the same number on both platforms.

    macOS has 0x0200 and Linux 0x40. Getting it wrong does not fail loudly —
    it opens with some other flag set — so it is spelled out here rather than
    inherited from a header nobody reads.
    """
    comptime if CompilationTarget.is_macos():
        return 0x0200
    return 0x40


def o_trunc() -> Int:
    """`O_TRUNC`: 0x0400 on macOS, 0x200 on Linux."""
    comptime if CompilationTarget.is_macos():
        return 0x0400
    return 0x200


def cstr(s: String) -> List[UInt8]:
    """A NUL-terminated copy, owned by the caller across the FFI call."""
    var out = List[UInt8]()
    out.extend(s.as_bytes())
    out.append(0)
    return out^


def open_file(path: String, flags: Int, mode: Int = 0o600) raises -> Int:
    """`open(2)`, as an fd.

    `flags` must have `O_CREAT` for `mode` to count.
    """
    var c_path = path
    var fd = libc.open(c_path.as_c_string_span(), c_int(flags), c_int(mode))
    if Int(fd) < 0:
        raise Error("memory_region: cannot open " + path)
    return Int(fd)


def close_fd(fd: Int):
    _ = libc.close(c_int(fd))


def file_size(path: String) raises -> Int:
    """The size of the file at `path`, from the standard library's `stat`.

    This used to be `lseek(fd, 0, SEEK_END)` through `external_call`. The
    standard library declares `lseek` too, for `FileHandle.seek`, with
    different argument types, and one program can't hold two declarations of
    one C function: any binary that used both failed to compile with
    "existing function with conflicting signature".
    """
    try:
        return Int(stat(path).st_size)
    except:
        raise Error("memory_region: cannot open " + path)


def truncate(fd: Int, size: Int) -> Bool:
    return libc.ftruncate(c_int(fd), libc.off_t(size)) == 0


def map_file(fd: Int, size: Int, writable: Bool) -> Int:
    """`mmap(..., MAP_SHARED)`; 0 when the kernel refused."""
    var prot = PROT_READ | PROT_WRITE if writable else PROT_READ
    var addr = Int(
        libc.mmap(c_size_t(size), c_int(prot), c_int(MAP_SHARED), c_int(fd), 0)
    )
    return 0 if addr == MAP_FAILED else addr


def unmap(addr: Int, size: Int):
    _ = libc.munmap(
        MutPointer[UInt8, MutUnsafeUntrackedOrigin](unsafe_from_address=addr),
        c_size_t(size),
    )
