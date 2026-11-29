// SPDX-License-Identifier: GPL-2.0
/* vibe /dev/input/eventX [ms] [strength 0-65535] -> one FF_RUMBLE effect (nolibc) */
/* minimal uapi subset (linux/input.h needs libc headers) */
#define EV_FF 0x15
#define FF_RUMBLE 0x50
struct ff_replay { unsigned short length, delay; };
struct ff_trigger { unsigned short button, interval; };
struct ff_rumble_effect { unsigned short strong_magnitude, weak_magnitude; };
struct ff_effect {
	unsigned short type; short id; unsigned short direction;
	struct ff_trigger trigger; struct ff_replay replay;
	union { struct ff_rumble_effect rumble; char pad[32]; long align; } u; /* largest member: periodic (32 B on 64-bit) */
};
struct input_event { long sec, usec; unsigned short type, code; int value; };
#define EVIOCSFF 0x40304580 /* _IOW('E', 0x80, struct ff_effect), sizeof=48 */

_Static_assert(sizeof(struct ff_effect) == 48, "ff_effect size");
_Static_assert(sizeof(struct input_event) == 24, "input_event size");

int main(int argc, char **argv)
{
	int ms = argc > 2 ? atoi(argv[2]) : 500;
	int st = argc > 3 ? atoi(argv[3]) : 0xc000;
	int fd = open(argc > 1 ? argv[1] : "/dev/input/event5", O_RDWR);
	struct ff_effect e;
	struct input_event ev;

	if (fd < 0) { printf("open failed %d\n", errno); return 1; }
	memset(&e, 0, sizeof(e));
	e.type = FF_RUMBLE; e.id = -1;
	e.u.rumble.strong_magnitude = st;
	e.replay.length = ms;
	if (ioctl(fd, EVIOCSFF, &e) < 0) { printf("EVIOCSFF failed %d\n", errno); return 1; }
	memset(&ev, 0, sizeof(ev));
	ev.type = EV_FF; ev.code = e.id; ev.value = 1;
	if (write(fd, &ev, sizeof(ev)) != sizeof(ev)) { printf("play failed %d\n", errno); return 1; }
	printf("vibrating %d ms id=%d\n", ms, e.id);
	usleep((ms + 100) * 1000);
	return 0;
}
