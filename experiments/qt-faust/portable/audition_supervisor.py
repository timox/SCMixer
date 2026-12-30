"""Contain the temporary toolchain. This process owns no other children."""
import ctypes
import os
import signal
import subprocess
import sys


def supervise_linux(command):
    # Adopt orphaned grandchildren (e.g. cc1plus) before starting the compiler.
    libc = ctypes.CDLL(None, use_errno=True)
    if libc.prctl(36, 1, 0, 0, 0):  # PR_SET_CHILD_SUBREAPER
        raise OSError(ctypes.get_errno(), "prctl(PR_SET_CHILD_SUBREAPER)")
    child = None
    cancelled = False

    def stop(*_):
        nonlocal cancelled
        cancelled = True
        if child is not None:
            try:
                os.killpg(child.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass

    signal.signal(signal.SIGTERM, stop)
    child = subprocess.Popen(command, start_new_session=True)
    if cancelled:
        stop()
    code = child.wait()
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
    # A nested subprocess timeout may already have killed the group leader.
    if code or cancelled:
        stop()
    while True:
        try:
            os.waitpid(-1, 0)
        except ChildProcessError:
            break
    return 1 if cancelled else code


def own_windows_job():
    # The driver is the only owner of the handle, which children do not inherit.
    # Killing it closes the job and terminates the whole toolchain.
    from ctypes import wintypes as w
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.CreateJobObjectW.restype = w.HANDLE
    kernel.GetCurrentProcess.restype = w.HANDLE
    job = kernel.CreateJobObjectW(None, None)
    if not job:
        raise ctypes.WinError(ctypes.get_last_error())
    # Query the native extended limits, including architecture-dependent padding.
    limits = ctypes.create_string_buffer(256)
    size = w.DWORD()
    handle = w.HANDLE(job)
    if not kernel.QueryInformationJobObject(handle, 9, limits, len(limits), ctypes.byref(size)):
        raise ctypes.WinError(ctypes.get_last_error())
    # JOBOBJECT_BASIC_LIMIT_INFORMATION starts with two LARGE_INTEGERs then LimitFlags.
    w.DWORD.from_buffer(limits, 16).value |= 0x2000  # JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
    if not kernel.SetInformationJobObject(handle, 9, limits, size.value):
        raise ctypes.WinError(ctypes.get_last_error())
    if not kernel.AssignProcessToJobObject(handle, w.HANDLE(kernel.GetCurrentProcess())):
        raise ctypes.WinError(ctypes.get_last_error())


if __name__ == "__main__":
    if sys.platform != "linux":
        raise RuntimeError("Linux required")
    sys.exit(supervise_linux(sys.argv[1:]))
