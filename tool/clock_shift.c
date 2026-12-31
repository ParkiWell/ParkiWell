// Shifts the wall clock of one simulator process to the time in SHOT_EPOCH, so
// sample records, greetings, and due doses are the same in every capture.
//
// tool/store_shots.sh compiles this into a temporary folder and loads it with
// an environment variable of the simulator. It is part of no app build.
#include <TargetConditionals.h>
#include <pthread.h>
#include <stdlib.h>
#include <sys/time.h>
#include <time.h>

#if !TARGET_OS_SIMULATOR
#error "Build this for the iOS Simulator only."
#endif

static time_t shift;

__attribute__((constructor)) static void begin(void) {
  const char *target = getenv("SHOT_EPOCH");
  struct timeval now;
  gettimeofday(&now, 0);
  if (target) shift = atol(target) - now.tv_sec;
}

static int shifted_gettimeofday(struct timeval *value, void *zone) {
  int result = gettimeofday(value, zone);
  if (value) value->tv_sec += shift;
  return result;
}

// Timers and video use the monotonic clocks, which stay as they are.
static int shifted_clock_gettime(clockid_t clock, struct timespec *value) {
  int result = clock_gettime(clock, value);
  if (clock == CLOCK_REALTIME) value->tv_sec += shift;
  return result;
}

static time_t shifted_time(time_t *value) {
  time_t result = time(0) + shift;
  if (value) *value = result;
  return result;
}

// A caller computes this deadline from the shifted clock, and the system
// compares it with the real one.
static int shifted_timedwait(pthread_cond_t *condition, pthread_mutex_t *mutex,
                             const struct timespec *deadline) {
  struct timespec real = *deadline;
  real.tv_sec -= shift;
  return pthread_cond_timedwait(condition, mutex, &real);
}

#define INTERPOSE(ours, theirs)                                     \
  __attribute__((used, section("__DATA,__interpose"))) static const \
      struct { const void *a, *b; } i_##theirs = {(void *)ours, (void *)theirs};
INTERPOSE(shifted_gettimeofday, gettimeofday)
INTERPOSE(shifted_clock_gettime, clock_gettime)
INTERPOSE(shifted_time, time)
INTERPOSE(shifted_timedwait, pthread_cond_timedwait)
