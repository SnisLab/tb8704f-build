// SPDX-License-Identifier: GPL-2.0
/* Reproduces libcutils __has_memfd_support() plus the other ashmem ioctls on a memfd. */
/* built with nolibc (see build-memfd-test.sh); nolibc.h is force-included */
#include <linux/fcntl.h>
#include <linux/mman.h>
#include <linux/ioctl.h>
#include <asm/unistd.h>

#ifndef MFD_ALLOW_SEALING
#define MFD_ALLOW_SEALING 2U
#endif
#ifndef MFD_CLOEXEC
#define MFD_CLOEXEC 1U
#endif
#ifndef F_ADD_SEALS
#define F_ADD_SEALS 1033
#endif
#ifndef F_SEAL_FUTURE_WRITE
#define F_SEAL_FUTURE_WRITE 0x0010
#endif

#define ASHMEM_NAME_LEN 256
#define __ASHMEMIOC 0x77
#define ASHMEM_SET_NAME _IOW(__ASHMEMIOC, 1, char[ASHMEM_NAME_LEN])
#define ASHMEM_GET_NAME _IOR(__ASHMEMIOC, 2, char[ASHMEM_NAME_LEN])
#define ASHMEM_GET_SIZE _IO(__ASHMEMIOC, 4)
#define ASHMEM_SET_PROT_MASK _IOW(__ASHMEMIOC, 5, unsigned long)
#define ASHMEM_GET_PROT_MASK _IO(__ASHMEMIOC, 6)

static long pg = 4096;
static int fails;
#define fcntl(fd, c, a) my_syscall3(__NR_fcntl, fd, c, a)
#define ftruncate(fd, l) my_syscall2(__NR_ftruncate, fd, l)
#define IOC(fd, c, a) ioctl(fd, c, (void *)(unsigned long)(a))
#define CHECK(c, ...) do { if (c) printf("ok   " __VA_ARGS__); else { printf("FAIL " __VA_ARGS__); fails++; } printf("\n"); } while (0)

int main(void)
{
	pg = getpagesize();
	int fd = syscall(__NR_memfd_create, "test_android_memfd", MFD_CLOEXEC | MFD_ALLOW_SEALING);
	if (fd < 0) { printf("FAIL memfd_create: %s\n", strerror(errno)); return 1; }

	CHECK(fcntl(fd, F_ADD_SEALS, F_SEAL_FUTURE_WRITE) == 0, "F_ADD_SEALS FUTURE_WRITE (%s)", strerror(errno));
	CHECK(ftruncate(fd, pg) == 0, "ftruncate(%ld)", pg);

	int sz = IOC(fd, ASHMEM_GET_SIZE, 0);
	CHECK(sz == pg, "ASHMEM_GET_SIZE = %d (want %ld, errno %s)", sz, pg, sz < 0 ? strerror(errno) : "-");

	char name[ASHMEM_NAME_LEN] = {0};
	int r = IOC(fd, ASHMEM_GET_NAME, name);
	CHECK(r == 0 && !strcmp(name, "test_android_memfd"), "ASHMEM_GET_NAME = '%s' (r=%d)", name, r);

	/* writes are sealed, so 0x2 must be absent */
	int pm = IOC(fd, ASHMEM_GET_PROT_MASK, 0);
	CHECK(pm >= 0 && !(pm & 0x2), "ASHMEM_GET_PROT_MASK (sealed) = 0x%x", pm);
	CHECK(IOC(fd, ASHMEM_SET_PROT_MASK, 0x3) == -1 && errno == EINVAL,
	      "SET_PROT_MASK +WRITE after seal -> EINVAL");

	/* fresh memfd: SET_PROT_MASK(R) adds the seal, GET reflects it */
	int fd2 = syscall(__NR_memfd_create, "prot_test", MFD_CLOEXEC | MFD_ALLOW_SEALING);
	pm = IOC(fd2, ASHMEM_GET_PROT_MASK, 0);
	CHECK(pm >= 0 && (pm & 0x2), "fresh memfd GET_PROT_MASK = 0x%x (has WRITE)", pm);
	r = IOC(fd2, ASHMEM_SET_PROT_MASK, 0x1);
	pm = IOC(fd2, ASHMEM_GET_PROT_MASK, 0);
	CHECK(r == 0 && pm >= 0 && !(pm & 0x2), "SET_PROT_MASK(R) -> GET = 0x%x", pm);

	printf(fails ? "FAIL\n" : "PASS\n");
	return fails ? 1 : 0;
}
