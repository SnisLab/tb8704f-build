// SPDX-License-Identifier: GPL-2.0
/* Minimal Bluetooth test for the TB-8704F initramfs (nolibc):
 * btscan [dev]  -> HCIDEVUP, then HCI inquiry (~10 s), prints found devices
 */
#define AF_BLUETOOTH	31
#define SOCK_RAW	3
#define BTPROTO_HCI	1
#define HCIDEVUP	0x400448c9	/* _IOW('H', 201, int) */
#define HCIINQUIRY	0x800448f0	/* _IOR('H', 240, int) */

struct inq_req {
	unsigned short dev_id, flags;
	unsigned char lap[3], length, num_rsp;
} __attribute__((packed));

struct inq_info {
	unsigned char bdaddr[6];
	unsigned char pscan_rep_mode, pscan_period_mode, pscan_mode;
	unsigned char dev_class[3];
	unsigned short clock_offset;
} __attribute__((packed));

static int socket(int d, int t, int p) { return my_syscall3(__NR_socket, d, t, p); }

int main(int argc, char **argv)
{
	int dev = argc > 1 ? atoi(argv[1]) : 0;
	int s = socket(AF_BLUETOOTH, SOCK_RAW, BTPROTO_HCI);
	static unsigned char buf[sizeof(struct inq_req) + 255 * sizeof(struct inq_info)];
	struct inq_req *r = (struct inq_req *)buf;
	struct inq_info *ii = (struct inq_info *)(buf + sizeof(*r));
	static const char hx[] = "0123456789abcdef";
	int ret, i, k;

	if (s < 0) {
		printf("socket failed: %d\n", s);
		return 1;
	}
	ret = ioctl(s, HCIDEVUP, (void *)(long)dev);
	printf("HCIDEVUP hci%d: %d (%s)\n", dev, ret,
	       ret == 0 ? "ok" : (errno == 114 ? "already up" : "error"));

	memset(buf, 0, sizeof(buf));
	r->dev_id = dev;
	r->flags = 1;			/* IREQ_CACHE_FLUSH */
	r->lap[0] = 0x33; r->lap[1] = 0x8b; r->lap[2] = 0x9e; /* GIAC */
	r->length = 8;			/* 8 * 1.28 s */
	r->num_rsp = 255;
	ret = ioctl(s, HCIINQUIRY, buf);
	if (ret < 0) {
		printf("HCIINQUIRY failed: errno=%d\n", errno);
		return 1;
	}
	for (i = 0; i < r->num_rsp; i++) {
		char m[18];
		for (k = 0; k < 6; k++) {	/* bdaddr is little endian */
			unsigned char b = ii[i].bdaddr[5 - k];
			m[k * 3] = hx[b >> 4];
			m[k * 3 + 1] = hx[b & 15];
			m[k * 3 + 2] = k < 5 ? ':' : 0;
		}
		printf("%s class=%02x%02x%02x\n", m, ii[i].dev_class[2],
		       ii[i].dev_class[1], ii[i].dev_class[0]);
	}
	printf("devices=%d\n", r->num_rsp);
	return 0;
}
