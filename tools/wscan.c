// SPDX-License-Identifier: GPL-2.0
/* Minimal WEXT Wi-Fi scanner for the TB-8704F test initramfs.
 * usage: wscan [ifname]   -> prints "bssid freq_mhz level_dbm ssid"
 */
/* built with tools/include/nolibc (no libc in the build container) */
/* stable WEXT ABI (include/uapi/linux/wireless.h) */
#define IFNAMSIZ	16
#define SIOCGIWFREQ	0x8B05
#define SIOCGIWAP	0x8B15
#define SIOCSIWSCAN	0x8B18
#define SIOCGIWSCAN	0x8B19
#define SIOCGIWESSID	0x8B1B
#define IWEVQUAL	0x8C01
struct iw_point { void *pointer; unsigned short length, flags; };
struct iwreq {
	char ifr_name[IFNAMSIZ];
	union { struct iw_point data; char pad[16]; } u;
};
#define AF_INET 2
#define SOCK_DGRAM 2
static int socket(int d, int t, int p) { return my_syscall3(__NR_socket, d, t, p); }

#define LCP 8 /* native 64-bit event header: u16 len, u16 cmd, pad to 8 */

int main(int argc, char **argv)
{
	const char *ifn = argc > 1 ? argv[1] : "wlan0";
	int s = socket(AF_INET, SOCK_DGRAM, 0);
	struct iwreq w;
	size_t sz = 65535;
	char *buf = malloc(sz);
	int tries;

	memset(&w, 0, sizeof(w));
	strncpy(w.ifr_name, ifn, IFNAMSIZ - 1);
	if (ioctl(s, SIOCSIWSCAN, &w) < 0) {
		printf("SIOCSIWSCAN failed: %s\n", strerror(errno));
		return 1;
	}
	for (tries = 0; tries < 30; tries++) {
		sleep(1);
		memset(&w, 0, sizeof(w));
		strncpy(w.ifr_name, ifn, IFNAMSIZ - 1);
		w.u.data.pointer = buf;
		w.u.data.length = sz;
		if (ioctl(s, SIOCGIWSCAN, &w) == 0)
			break;
		if (errno != EAGAIN) {
			printf("SIOCGIWSCAN failed: %s\n", strerror(errno));
			return 1;
		}
	}
	if (tries == 30) {
		printf("scan timeout\n");
		return 1;
	}

	char *p = buf, *end = buf + w.u.data.length;
	unsigned char mac[6] = {0};
	int freq = 0, level = 0, n = 0;
	char ssid[33];

	while (p + LCP <= end) {
		unsigned short len, cmd;

		memcpy(&len, p, 2);
		memcpy(&cmd, p + 2, 2);
		if (len < LCP || p + len > end)
			break;
		switch (cmd) {
		case SIOCGIWAP:
			memcpy(mac, p + LCP + 2, 6); /* sockaddr: family + data */
			break;
		case SIOCGIWFREQ: {
			int m; short e;
			memcpy(&m, p + LCP, 4);
			memcpy(&e, p + LCP + 4, 2);
			double f = m;
			while (e-- > 0) f *= 10;
			freq = f > 1e6 ? (int)(f / 1e6) : (int)f;
			break;
		}
		case IWEVQUAL:
			level = (signed char)p[LCP + 1];
			break;
		case SIOCGIWESSID: {
			unsigned short l;
			memcpy(&l, p + LCP, 2);
			if (l > 32) l = 32;
			memcpy(ssid, p + LCP + 8, l); /* iw_point: len/flags at +0, data at +8 (native 64-bit) */
			ssid[l] = 0;
			{
				static const char hx[] = "0123456789abcdef";
				char m[18];
				int k;
				for (k = 0; k < 6; k++) {
					m[k * 3] = hx[mac[k] >> 4];
					m[k * 3 + 1] = hx[mac[k] & 15];
					m[k * 3 + 2] = k < 5 ? ':' : 0;
				}
				printf("%s freq=%d level=%d ssid=%s\n", m, freq, level,
				       ssid[0] ? ssid : "<hidden>");
			}
			n++;
			break;
		}
		}
		p += len;
	}
	printf("networks=%d\n", n);
	return 0;
}
