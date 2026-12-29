/* runaway START SPEED MOST: takes START MB at once, then SPEED MB each second up to MOST. It can never take more than 3 GB. */
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <time.h>
#include <unistd.h>
int main(int n, char **w) {
	if (n < 4) return 2;
	prctl(PR_SET_PDEATHSIG, SIGKILL);
	setrlimit(RLIMIT_AS, &(struct rlimit){3ul << 30, 3ul << 30});
	double start = atof(w[1]), speed = atof(w[2]), most = atof(w[3]), have = 0;
	struct timespec a, b;
	clock_gettime(CLOCK_MONOTONIC, &a);
	for (;;) {
		clock_gettime(CLOCK_MONOTONIC, &b);
		double t = b.tv_sec - a.tv_sec + (b.tv_nsec - a.tv_nsec) / 1e9, want = start + speed * t;
		if (want > most) want = most;
		while (have + 1 <= want) { char *p = mmap(0, 1 << 20, 3, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); if (p == MAP_FAILED) return 3; for (int i = 0; i < 1 << 20; i += 4096) p[i] = 1; have++; }
		usleep(2000);
	}
}
