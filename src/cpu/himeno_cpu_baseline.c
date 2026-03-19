#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>

#include "../shared/himeno_problem.h"

static float jacobi(int nn,
                    const HimenoDims *dims,
                    const float *coeff_pack,
                    float *p,
                    const float *bnd,
                    const float *wrk1,
                    float *wrk2);
static double read_target_seconds(int argc, char *argv[]);
static void print_usage(const char *argv0);
static double second(void);
static size_t index_3d(const HimenoDims *dims, int i, int j, int k);

static float omega = 0.8f;

int
main(int argc, char *argv[])
{
  HimenoDims dims;
  HimenoProblem problem;
  float *p;
  float *bnd;
  float *wrk1;
  float *wrk2;
  const float *coeff_pack;
  float gosa;
  double cpu0;
  double cpu1;
  double cpu;
  double flop;
  double measured_mflops;
  double target_seconds;
  char size[10];
  char layout_message[128];
  int nn;

  if (argc >= 2) {
    snprintf(size, sizeof(size), "%s", argv[1]);
  } else {
    print_usage(argv[0]);
    printf("Grid-size = ");
    if (scanf("%9s", size) != 1) {
      fprintf(stderr, "Failed to read grid size.\n");
      return 1;
    }
    printf("\n");
  }

  target_seconds = read_target_seconds(argc, argv);
  if (!himeno_dims_from_label(size, &dims)) {
    fprintf(stderr, "Invalid grid size: %s\n", size);
    return 6;
  }

  himeno_problem_init(&problem);
  if (!himeno_problem_alloc(&problem, &dims)) {
    fprintf(stderr, "Failed to allocate Himeno problem storage.\n");
    return 3;
  }
  himeno_problem_fill(&problem);
  if (!himeno_problem_validate_layout(&problem, layout_message, sizeof(layout_message))) {
    fprintf(stderr, "Invalid layout: %s\n", layout_message);
    himeno_problem_free(&problem);
    return 4;
  }

  p = himeno_problem_buffer(&problem, HIMENO_BUFFER_P);
  bnd = himeno_problem_buffer(&problem, HIMENO_BUFFER_BND);
  wrk1 = himeno_problem_buffer(&problem, HIMENO_BUFFER_WRK1);
  wrk2 = himeno_problem_buffer(&problem, HIMENO_BUFFER_WRK2);
  coeff_pack = himeno_problem_buffer_const(&problem, HIMENO_BUFFER_COEFF_PACK);

  printf("mimax = %d mjmax = %d mkmax = %d\n", dims.mimax, dims.mjmax, dims.mkmax);
  printf("imax = %d jmax = %d kmax = %d\n", dims.imax, dims.jmax, dims.kmax);
  himeno_problem_print_summary(&problem, stdout);

  nn = 3;
  printf("Start rehearsal measurement process.\n");
  printf("Measure the performance in %d times.\n\n", nn);

  cpu0 = second();
  gosa = jacobi(nn, &dims, coeff_pack, p, bnd, wrk1, wrk2);
  cpu1 = second();
  cpu = cpu1 - cpu0;
  flop = himeno_fflop(&dims);

  printf("Rehearsal MFLOPS: %.6f time(s): %.6f %e\n\n",
         flop / cpu * 1.0e-6 * (double)nn, cpu, gosa);

  nn = (int)(target_seconds / (cpu / 3.0));
  if (nn < 1) {
    nn = 1;
  }

  printf("Now, start the actual measurement process.\n");
  printf("The loop will be executed %d times.\n", nn);
  printf("Target seconds: %.3f\n\n", target_seconds);

  cpu0 = second();
  gosa = jacobi(nn, &dims, coeff_pack, p, bnd, wrk1, wrk2);
  cpu1 = second();
  cpu = cpu1 - cpu0;
  measured_mflops = flop / cpu * 1.0e-6 * (double)nn;

  printf("Loop executed for %d times\n", nn);
  printf("Gosa : %e\n", gosa);
  printf("MFLOPS measured : %.6f\tcpu : %.6f\n", measured_mflops, cpu);
  printf("Score based on Pentium III 600MHz using Fortran 77: %.6f\n",
         measured_mflops / 82.0);
  printf("RESULT size=%s target_seconds=%.3f loop_count=%d mflops=%.6f cpu_seconds=%.6f gosa=%e\n",
         size, target_seconds, nn, measured_mflops, cpu, gosa);

  himeno_problem_free(&problem);
  return 0;
}

static void
print_usage(const char *argv0)
{
  printf("Usage: %s <XS|S|M|L|XL> [target-seconds]\n", argv0);
  printf("For example:\n");
  printf("  XS (32x32x64)\n");
  printf("  S  (64x64x128)\n");
  printf("  M  (128x128x256)\n");
  printf("  L  (256x256x512)\n");
  printf("  XL (512x512x1024)\n\n");
}

static double
read_target_seconds(int argc, char *argv[])
{
  char *end = NULL;
  const char *raw = NULL;
  double target_seconds = 60.0;

  if (argc >= 3) {
    raw = argv[2];
  } else {
    raw = getenv("HIMENO_TARGET_SECONDS");
  }

  if (raw == NULL || raw[0] == '\0') {
    return target_seconds;
  }

  errno = 0;
  target_seconds = strtod(raw, &end);
  if (errno != 0 || end == raw || *end != '\0' || target_seconds <= 0.0) {
    fprintf(stderr, "Invalid target seconds: %s\n", raw);
    exit(2);
  }

  return target_seconds;
}

static size_t
index_3d(const HimenoDims *dims, int i, int j, int k)
{
  return (((size_t)i * (size_t)dims->mjmax) + (size_t)j) * (size_t)dims->mkmax + (size_t)k;
}

static float
jacobi(int nn,
       const HimenoDims *dims,
       const float *coeff_pack,
       float *p,
       const float *bnd,
       const float *wrk1,
       float *wrk2)
{
  int i;
  int j;
  int k;
  int n;
  float gosa;
  float s0;
  float ss;
  size_t coeff_base;
  const float *coeff;

  for (n = 0; n < nn; n++) {
    gosa = 0.0f;

    for (i = 1; i < dims->imax; i++) {
      for (j = 1; j < dims->jmax; j++) {
        for (k = 1; k < dims->kmax; k++) {
          size_t center = index_3d(dims, i, j, k);
          coeff_base = center * HIMENO_COEFF_PACK_FLOATS_PER_CELL;
          coeff = coeff_pack + coeff_base;
          s0 = coeff[0u] * p[index_3d(dims, i + 1, j, k)]
             + coeff[1u] * p[index_3d(dims, i, j + 1, k)]
             + coeff[2u] * p[index_3d(dims, i, j, k + 1)]
             + coeff[4u]
               * (p[index_3d(dims, i + 1, j + 1, k)] - p[index_3d(dims, i + 1, j - 1, k)]
               -  p[index_3d(dims, i - 1, j + 1, k)] + p[index_3d(dims, i - 1, j - 1, k)])
             + coeff[5u]
               * (p[index_3d(dims, i, j + 1, k + 1)] - p[index_3d(dims, i, j - 1, k + 1)]
               -  p[index_3d(dims, i, j + 1, k - 1)] + p[index_3d(dims, i, j - 1, k - 1)])
             + coeff[6u]
               * (p[index_3d(dims, i + 1, j, k + 1)] - p[index_3d(dims, i - 1, j, k + 1)]
               -  p[index_3d(dims, i + 1, j, k - 1)] + p[index_3d(dims, i - 1, j, k - 1)])
             + coeff[7u] * p[index_3d(dims, i - 1, j, k)]
             + coeff[8u] * p[index_3d(dims, i, j - 1, k)]
             + coeff[9u] * p[index_3d(dims, i, j, k - 1)]
             + wrk1[center];

          ss = (s0 * coeff[3u] - p[center]) * bnd[center];
          gosa += ss * ss;
          wrk2[center] = p[center] + omega * ss;
        }
      }
    }

    for (i = 1; i < dims->imax; i++) {
      for (j = 1; j < dims->jmax; j++) {
        for (k = 1; k < dims->kmax; k++) {
          size_t center = index_3d(dims, i, j, k);
          p[center] = wrk2[center];
        }
      }
    }
  }

  return gosa;
}

static double
second(void)
{
  struct timeval tm;
  double t;
  static int base_sec = 0;
  static int base_usec = 0;

  gettimeofday(&tm, NULL);

  if (base_sec == 0 && base_usec == 0) {
    base_sec = (int)tm.tv_sec;
    base_usec = (int)tm.tv_usec;
    return 0.0;
  }

  t = (double)(tm.tv_sec - base_sec) +
      ((double)(tm.tv_usec - base_usec)) / 1.0e6;
  return t;
}
