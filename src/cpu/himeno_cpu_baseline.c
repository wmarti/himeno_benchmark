#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>

#define HIMENO_CACHELINE_BYTES 64
#define HIMENO_INTERIOR_BIAS_BYTES (HIMENO_CACHELINE_BYTES - sizeof(float))
#define MR(mt,n,r,c,d)  mt->m[(n) * mt->mrows * mt->mcols * mt->mdeps + (r) * mt->mcols * mt->mdeps + (c) * mt->mdeps + (d)]
#define DEFAULT_TARGET_SECONDS 60.0

struct Mat {
  void *base;
  float *m;
  int mnums;
  int mrows;
  int mcols;
  int mdeps;
};

typedef struct Mat Matrix;

static int new_mat(Matrix *mat, int mnums, int mrows, int mcols, int mdeps);
static void clear_mat(Matrix *mat);
static void set_param(int dims[], const char *size);
static void mat_set(Matrix *mat, int plane, float value);
static void mat_set_init(Matrix *mat);
static void copy_interior(Matrix *restrict dst, Matrix *restrict src);
static float jacobi(int n,
                    Matrix *restrict m1, Matrix *restrict m2, Matrix *restrict m3,
                    Matrix *restrict m4, Matrix *restrict m5, Matrix *restrict m6,
                    Matrix *restrict m7);
static double fflop(int mx, int my, int mz);
static double mflops(int nn, double cpu, double flop);
static double second(void);
static double read_target_seconds(int argc, char *argv[]);
static void require_alloc(const char *name, int ok);
static void print_usage(const char *argv0);

static float omega = 0.8f;
static Matrix a;
static Matrix b;
static Matrix c;
static Matrix p;
static Matrix bnd;
static Matrix wrk1;
static Matrix wrk2;

int
main(int argc, char *argv[])
{
  int nn;
  int imax, jmax, kmax;
  int mimax, mjmax, mkmax, dims[3];
  float gosa;
  double cpu0, cpu1, cpu, flop, target_seconds;
  double measured_mflops;
  char size[10];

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
  set_param(dims, size);

  mimax = dims[0];
  mjmax = dims[1];
  mkmax = dims[2];
  imax = mimax - 1;
  jmax = mjmax - 1;
  kmax = mkmax - 1;

  printf("mimax = %d mjmax = %d mkmax = %d\n", mimax, mjmax, mkmax);
  printf("imax = %d jmax = %d kmax = %d\n", imax, jmax, kmax);

  require_alloc("p", new_mat(&p, 1, mimax, mjmax, mkmax));
  require_alloc("bnd", new_mat(&bnd, 1, mimax, mjmax, mkmax));
  require_alloc("wrk1", new_mat(&wrk1, 1, mimax, mjmax, mkmax));
  require_alloc("wrk2", new_mat(&wrk2, 1, mimax, mjmax, mkmax));
  require_alloc("a", new_mat(&a, 4, mimax, mjmax, mkmax));
  require_alloc("b", new_mat(&b, 3, mimax, mjmax, mkmax));
  require_alloc("c", new_mat(&c, 3, mimax, mjmax, mkmax));

  mat_set_init(&p);
  mat_set(&bnd, 0, 1.0f);
  mat_set(&wrk1, 0, 0.0f);
  mat_set(&wrk2, 0, 0.0f);
  mat_set(&a, 0, 1.0f);
  mat_set(&a, 1, 1.0f);
  mat_set(&a, 2, 1.0f);
  mat_set(&a, 3, 1.0f / 6.0f);
  mat_set(&b, 0, 0.0f);
  mat_set(&b, 1, 0.0f);
  mat_set(&b, 2, 0.0f);
  mat_set(&c, 0, 1.0f);
  mat_set(&c, 1, 1.0f);
  mat_set(&c, 2, 1.0f);

  nn = 3;
  printf("Start rehearsal measurement process.\n");
  printf("Measure the performance in %d times.\n\n", nn);

  cpu0 = second();
  gosa = jacobi(nn, &a, &b, &c, &p, &bnd, &wrk1, &wrk2);
  cpu1 = second();
  cpu = cpu1 - cpu0;
  flop = fflop(imax, jmax, kmax);

  printf("Rehearsal MFLOPS: %.6f time(s): %.6f %e\n\n",
         mflops(nn, cpu, flop), cpu, gosa);

  nn = (int)(target_seconds / (cpu / 3.0));
  if (nn < 1) {
    nn = 1;
  }

  printf("Now, start the actual measurement process.\n");
  printf("The loop will be executed %d times.\n", nn);
  printf("Target seconds: %.3f\n\n", target_seconds);

  cpu0 = second();
  gosa = jacobi(nn, &a, &b, &c, &p, &bnd, &wrk1, &wrk2);
  cpu1 = second();
  cpu = cpu1 - cpu0;
  measured_mflops = mflops(nn, cpu, flop);

  printf("Loop executed for %d times\n", nn);
  printf("Gosa : %e\n", gosa);
  printf("MFLOPS measured : %.6f\tcpu : %.6f\n", measured_mflops, cpu);
  printf("Score based on Pentium III 600MHz using Fortran 77: %.6f\n",
         measured_mflops / 82.0);
  printf("RESULT size=%s target_seconds=%.3f loop_count=%d mflops=%.6f cpu_seconds=%.6f gosa=%e\n",
         size, target_seconds, nn, measured_mflops, cpu, gosa);

  clear_mat(&p);
  clear_mat(&bnd);
  clear_mat(&wrk1);
  clear_mat(&wrk2);
  clear_mat(&a);
  clear_mat(&b);
  clear_mat(&c);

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
  double target_seconds = DEFAULT_TARGET_SECONDS;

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

static void
require_alloc(const char *name, int ok)
{
  if (ok) {
    return;
  }

  fprintf(stderr, "Allocation failed for %s\n", name);
  exit(3);
}

static double
fflop(int mx, int my, int mz)
{
  return (double)(mz - 2) * (double)(my - 2) * (double)(mx - 2) * 34.0;
}

static double
mflops(int nn, double cpu, double flop)
{
  return flop / cpu * 1.0e-6 * (double)nn;
}

static void
set_param(int dims[], const char *size)
{
  if (strcmp(size, "XS") == 0 || strcmp(size, "xs") == 0) {
    dims[0] = 32;
    dims[1] = 32;
    dims[2] = 64;
    return;
  }
  if (strcmp(size, "S") == 0 || strcmp(size, "s") == 0) {
    dims[0] = 64;
    dims[1] = 64;
    dims[2] = 128;
    return;
  }
  if (strcmp(size, "M") == 0 || strcmp(size, "m") == 0) {
    dims[0] = 128;
    dims[1] = 128;
    dims[2] = 256;
    return;
  }
  if (strcmp(size, "L") == 0 || strcmp(size, "l") == 0) {
    dims[0] = 256;
    dims[1] = 256;
    dims[2] = 512;
    return;
  }
  if (strcmp(size, "XL") == 0 || strcmp(size, "xl") == 0) {
    dims[0] = 512;
    dims[1] = 512;
    dims[2] = 1024;
    return;
  }

  fprintf(stderr, "Invalid grid size: %s\n", size);
  exit(6);
}

static int
new_mat(Matrix *mat, int mnums, int mrows, int mcols, int mdeps)
{
  const size_t element_count = (size_t)mnums * (size_t)mrows * (size_t)mcols *
                               (size_t)mdeps;
  const size_t bytes = element_count * sizeof(float);
  const size_t total_bytes = bytes + 2 * HIMENO_CACHELINE_BYTES;
  uintptr_t raw_addr;
  uintptr_t aligned_addr;
  void *raw = malloc(total_bytes);
  /* Bias the logical matrix start so the hot interior k=1 cell is cache-line aligned. */

  mat->base = NULL;
  mat->m = NULL;
  mat->mnums = mnums;
  mat->mrows = mrows;
  mat->mcols = mcols;
  mat->mdeps = mdeps;

  if (raw == NULL) {
    return 0;
  }

  raw_addr = (uintptr_t)raw;
  aligned_addr = (raw_addr + (HIMENO_CACHELINE_BYTES - 1)) &
                 ~(uintptr_t)(HIMENO_CACHELINE_BYTES - 1);
  mat->base = raw;
  mat->m = (float *)(aligned_addr + HIMENO_INTERIOR_BIAS_BYTES);

  return 1;
}

static void
copy_interior(Matrix *restrict dst, Matrix *restrict src)
{
  const size_t row_stride = (size_t)dst->mcols * (size_t)dst->mdeps;
  const size_t col_stride = (size_t)dst->mdeps;
  const size_t copy_bytes = (size_t)(dst->mdeps - 2) * sizeof(float);
  int i, j;
  float *restrict dst_data = dst->m;
  const float *restrict src_data = src->m;

  for (i = 1; i < dst->mrows - 1; i++) {
    const size_t i_base = (size_t)i * row_stride;

    for (j = 1; j < dst->mcols - 1; j++) {
      const size_t idx = i_base + (size_t)j * col_stride + 1;
      memcpy(dst_data + idx, src_data + idx, copy_bytes);
    }
  }
}

static void
clear_mat(Matrix *mat)
{
  if (mat->base != NULL) {
    free(mat->base);
  }
  mat->base = NULL;
  mat->m = NULL;
  mat->mnums = 0;
  mat->mrows = 0;
  mat->mcols = 0;
  mat->mdeps = 0;
}

static void
mat_set(Matrix *mat, int plane, float value)
{
  int i, j, k;

  for (i = 0; i < mat->mrows; i++) {
    for (j = 0; j < mat->mcols; j++) {
      for (k = 0; k < mat->mdeps; k++) {
        MR(mat, plane, i, j, k) = value;
      }
    }
  }
}

static void
mat_set_init(Matrix *mat)
{
  int i, j, k;

  for (i = 0; i < mat->mrows; i++) {
    for (j = 0; j < mat->mcols; j++) {
      for (k = 0; k < mat->mdeps; k++) {
        MR(mat, 0, i, j, k) = (float)(i * i) /
                              (float)((mat->mrows - 1) * (mat->mrows - 1));
      }
    }
  }
}

static float
jacobi(int nn,
       Matrix *restrict a, Matrix *restrict b, Matrix *restrict c,
       Matrix *restrict p, Matrix *restrict bnd,
       Matrix *restrict wrk1, Matrix *restrict wrk2)
{
  int i, j, k, n;
  int imax, jmax, kmax;
  float gosa, s0, ss;
  const size_t row_stride = (size_t)p->mcols * (size_t)p->mdeps;
  const size_t col_stride = (size_t)p->mdeps;
  const size_t plane_stride = row_stride * (size_t)p->mrows;
  const float *restrict a_data = a->m;
  const float *restrict b_data = b->m;
  const float *restrict c_data = c->m;
  float *restrict p_data = p->m;
  const float *restrict bnd_data = bnd->m;
  const float *restrict wrk1_data = wrk1->m;
  float *restrict wrk2_data = wrk2->m;

#define ASSUME_ALIGNED_64(ptr) (__builtin_assume_aligned((ptr), HIMENO_CACHELINE_BYTES))

#define SHIFT_NEIGHBOR_ROW(km1, kcur, kp1, base_ptr) do { \
    (km1) = (kcur); \
    (kcur) = (kp1); \
    (base_ptr)++; \
    (kp1) = (base_ptr)[2]; \
  } while (0)

  imax = p->mrows - 1;
  jmax = p->mcols - 1;
  kmax = p->mdeps - 1;

  for (n = 0; n < nn; n++) {
    gosa = 0.0f;

    for (i = 1; i < imax; i++) {
      const size_t i_base = (size_t)i * row_stride;

      for (j = 1; j < jmax; j++) {
        const size_t j_base = (size_t)j * col_stride;
        const size_t idx_base = i_base + j_base + 1;
        const float *restrict p_i_j = ASSUME_ALIGNED_64(p_data + idx_base);
        const float *restrict p_im1_jm1 = p_i_j - row_stride - col_stride;
        const float *restrict p_im1_j = p_im1_jm1 + col_stride;
        const float *restrict p_im1_jp1 = p_im1_j + col_stride;
        const float *restrict p_i_jm1 = p_im1_jm1 + row_stride;
        const float *restrict p_i_jp1 = p_i_j + col_stride;
        const float *restrict p_ip1_jm1 = p_i_jm1 + row_stride;
        const float *restrict p_ip1_j = p_ip1_jm1 + col_stride;
        const float *restrict p_ip1_jp1 = p_i_jp1 + row_stride;
        const float *restrict a0_row = ASSUME_ALIGNED_64(a_data + idx_base);
        const float *restrict a1_row = a0_row + plane_stride;
        const float *restrict a2_row = a1_row + plane_stride;
        const float *restrict a3_row = a2_row + plane_stride;
        const float *restrict b0_row = ASSUME_ALIGNED_64(b_data + idx_base);
        const float *restrict b1_row = b0_row + plane_stride;
        const float *restrict b2_row = b1_row + plane_stride;
        const float *restrict c0_row = ASSUME_ALIGNED_64(c_data + idx_base);
        const float *restrict c1_row = c0_row + plane_stride;
        const float *restrict c2_row = c1_row + plane_stride;
        const float *restrict bnd_row = ASSUME_ALIGNED_64(bnd_data + idx_base);
        const float *restrict wrk1_row = ASSUME_ALIGNED_64(wrk1_data + idx_base);
        float *restrict wrk2_row = ASSUME_ALIGNED_64(wrk2_data + idx_base);
        size_t idx = idx_base;
        float p_im1_jm1_km1 = p_im1_jm1[0];
        float p_im1_jm1_k = p_im1_jm1[1];
        float p_im1_jm1_kp1 = p_im1_jm1[2];
        float p_im1_j_km1 = p_im1_j[0];
        float p_im1_j_k = p_im1_j[1];
        float p_im1_j_kp1 = p_im1_j[2];
        float p_im1_jp1_km1 = p_im1_jp1[0];
        float p_im1_jp1_k = p_im1_jp1[1];
        float p_im1_jp1_kp1 = p_im1_jp1[2];
        float p_i_jm1_km1 = p_i_jm1[0];
        float p_i_jm1_k = p_i_jm1[1];
        float p_i_jm1_kp1 = p_i_jm1[2];
        float p_i_j_km1 = p_i_j[0];
        float p_i_j_k = p_i_j[1];
        float p_i_j_kp1 = p_i_j[2];
        float p_i_jp1_km1 = p_i_jp1[0];
        float p_i_jp1_k = p_i_jp1[1];
        float p_i_jp1_kp1 = p_i_jp1[2];
        float p_ip1_jm1_km1 = p_ip1_jm1[0];
        float p_ip1_jm1_k = p_ip1_jm1[1];
        float p_ip1_jm1_kp1 = p_ip1_jm1[2];
        float p_ip1_j_km1 = p_ip1_j[0];
        float p_ip1_j_k = p_ip1_j[1];
        float p_ip1_j_kp1 = p_ip1_j[2];
        float p_ip1_jp1_km1 = p_ip1_jp1[0];
        float p_ip1_jp1_k = p_ip1_jp1[1];
        float p_ip1_jp1_kp1 = p_ip1_jp1[2];

        for (k = 1; k < kmax; k++, idx++) {
          const float p_center = p_i_j_k;
          const float a0 = a0_row[0];
          const float a1 = a1_row[0];
          const float a2 = a2_row[0];
          const float a3 = a3_row[0];
          const float b0 = b0_row[0];
          const float b1 = b1_row[0];
          const float b2 = b2_row[0];
          const float c0 = c0_row[0];
          const float c1 = c1_row[0];
          const float c2 = c2_row[0];

          s0 = a0 * p_ip1_j_k
             + a1 * p_i_jp1_k
             + a2 * p_i_j_kp1
             + b0 * (p_ip1_jp1_k - p_ip1_jm1_k - p_im1_jp1_k + p_im1_jm1_k)
             + b1 * (p_i_jp1_kp1 - p_i_jm1_kp1 - p_i_jp1_km1 + p_i_jm1_km1)
             + b2 * (p_ip1_j_kp1 - p_im1_j_kp1 - p_ip1_j_km1 + p_im1_j_km1)
          + c0 * p_data[idx - row_stride]
          + c1 * p_data[idx - col_stride]
          + c2 * p_data[idx - 1]
          + wrk1_row[0];

          ss = (s0 * a3 - p_center) * bnd_row[0];

          gosa += ss * ss;
          wrk2_row[0] = p_center + omega * ss;

          SHIFT_NEIGHBOR_ROW(p_im1_jm1_km1, p_im1_jm1_k, p_im1_jm1_kp1, p_im1_jm1);
          SHIFT_NEIGHBOR_ROW(p_im1_j_km1, p_im1_j_k, p_im1_j_kp1, p_im1_j);
          SHIFT_NEIGHBOR_ROW(p_im1_jp1_km1, p_im1_jp1_k, p_im1_jp1_kp1, p_im1_jp1);
          SHIFT_NEIGHBOR_ROW(p_i_jm1_km1, p_i_jm1_k, p_i_jm1_kp1, p_i_jm1);
          SHIFT_NEIGHBOR_ROW(p_i_j_km1, p_i_j_k, p_i_j_kp1, p_i_j);
          SHIFT_NEIGHBOR_ROW(p_i_jp1_km1, p_i_jp1_k, p_i_jp1_kp1, p_i_jp1);
          SHIFT_NEIGHBOR_ROW(p_ip1_jm1_km1, p_ip1_jm1_k, p_ip1_jm1_kp1, p_ip1_jm1);
          SHIFT_NEIGHBOR_ROW(p_ip1_j_km1, p_ip1_j_k, p_ip1_j_kp1, p_ip1_j);
          SHIFT_NEIGHBOR_ROW(p_ip1_jp1_km1, p_ip1_jp1_k, p_ip1_jp1_kp1, p_ip1_jp1);
          idx++;
          a0_row++;
          a1_row++;
          a2_row++;
          a3_row++;
          b0_row++;
          b1_row++;
          b2_row++;
          c0_row++;
          c1_row++;
          c2_row++;
          bnd_row++;
          wrk1_row++;
          wrk2_row++;
        }
      }
    }

    copy_interior(p, wrk2);
  }

  return gosa;

#undef SHIFT_NEIGHBOR_ROW
#undef ASSUME_ALIGNED_64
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
