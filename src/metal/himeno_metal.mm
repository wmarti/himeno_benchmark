#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

#include <cstdint>
#include <errno.h>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <sys/time.h>

#define MR(mt,n,r,c,d)  mt->m[(n) * mt->mrows * mt->mcols * mt->mdeps + (r) * mt->mcols * mt->mdeps + (c) * mt->mdeps + (d)]
#define DEFAULT_TARGET_SECONDS 60.0
#define DEFAULT_TOLERANCE 1.0e-4f

struct Mat {
  float *m;
  int mnums;
  int mrows;
  int mcols;
  int mdeps;
};

typedef struct Mat Matrix;

typedef struct {
  uint32_t mrows;
  uint32_t mcols;
  uint32_t mdeps;
  uint32_t imax;
  uint32_t jmax;
  uint32_t kmax;
  float omega;
} Params;

typedef struct {
  __strong id<MTLDevice> device;
  __strong id<MTLCommandQueue> queue;
  __strong id<MTLLibrary> library;
  __strong id<MTLComputePipelineState> pipeline;
} MetalContext;

typedef struct {
  double seconds;
  float mflops;
} RunStats;

static const int kDefaultCommandBufferBatchIterations = 128;
static const int kRehearsalBatchIterations[] = {16, 32, 64, 128, 256};

static int new_mat(Matrix *mat, int mnums, int mrows, int mcols, int mdeps);
static void clear_mat(Matrix *mat);
static void set_param(int dims[], const char *size);
static void mat_set(Matrix *mat, int plane, float value);
static void mat_set_init(Matrix *mat);
static void copy_mat(Matrix *dst, const Matrix *src);
static float jacobi_cpu(int n, Matrix *a, Matrix *b, Matrix *c,
                        Matrix *p, Matrix *bnd, Matrix *wrk1, Matrix *wrk2);
static double fflop(int mx, int my, int mz);
static double mflops(int nn, double cpu, double flop);
static double second(void);
static double read_target_seconds(int argc, char *argv[]);
static void require_alloc(const char *name, int ok);
static void require_buffer(const char *name, id<MTLBuffer> buffer);
static void print_usage(const char *argv0);
static bool setup_metal(MetalContext *ctx, const char *library_path);
static void destroy_metal(MetalContext *ctx);
static id<MTLBuffer> make_buffer(id<MTLDevice> device, size_t bytes, const void *initial);
static MTLSize tiled_threadgroup_size(void);
static MTLSize tiled_threadgroup_count(const Params *params);
static int choose_tiled_batch_iterations(const MetalContext *ctx,
                                         id<MTLBuffer> a_buf,
                                         id<MTLBuffer> b_buf,
                                         id<MTLBuffer> c_buf,
                                         id<MTLBuffer> p_buf,
                                         id<MTLBuffer> bnd_buf,
                                         id<MTLBuffer> wrk1_buf,
                                         id<MTLBuffer> wrk2_buf,
                                         const Matrix *p_init,
                                         size_t bytes_p,
                                         const Params &params,
                                         int rehearsal_iterations,
                                         RunStats *best_stats_out);
static RunStats run_gpu_iterations(const MetalContext *ctx,
                                   id<MTLBuffer> a_buf,
                                   id<MTLBuffer> b_buf,
                                   id<MTLBuffer> c_buf,
                                   id<MTLBuffer> p_buf,
                                   id<MTLBuffer> bnd_buf,
                                   id<MTLBuffer> wrk1_buf,
                                   id<MTLBuffer> wrk2_buf,
                                   const Params &params,
                                   int nn,
                                   int command_buffer_batch_iterations,
                                   id<MTLBuffer> *final_state_out);
static float max_abs_diff(const Matrix *lhs, const Matrix *rhs, int mrows, int mcols, int mdeps, int *out_i, int *out_j, int *out_k);
static void reset_buffer_from_matrix(id<MTLBuffer> buffer, const Matrix *mat, size_t bytes);
static void copy_buffer_to_matrix(Matrix *mat, id<MTLBuffer> buffer, size_t bytes);

static float omega = 0.8f;
static const char *kMetallibPath = "build/himeno_kernels.metallib";

int
main(int argc, char *argv[])
{
  @autoreleasepool {
    int nn;
    int imax, jmax, kmax;
    int mimax, mjmax, mkmax, dims[3];
    float cpu_gosa;
    double cpu0, cpu1, cpu_seconds, target_seconds;
    double gpu_seconds;
    double gpu_mflops, cpu_mflops;
    float tolerance = DEFAULT_TOLERANCE;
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

    Matrix a{};
    Matrix b{};
    Matrix c{};
    Matrix p_init{};
    Matrix p_cpu{};
    Matrix wrk1{};
    Matrix wrk2_cpu{};
    Matrix p_gpu{};
    Matrix wrk2_gpu{};
    Matrix bnd{};

    require_alloc("a", new_mat(&a, 4, mimax, mjmax, mkmax));
    require_alloc("b", new_mat(&b, 3, mimax, mjmax, mkmax));
    require_alloc("c", new_mat(&c, 3, mimax, mjmax, mkmax));
    require_alloc("p_init", new_mat(&p_init, 1, mimax, mjmax, mkmax));
    require_alloc("p_cpu", new_mat(&p_cpu, 1, mimax, mjmax, mkmax));
    require_alloc("wrk1", new_mat(&wrk1, 1, mimax, mjmax, mkmax));
    require_alloc("wrk2_cpu", new_mat(&wrk2_cpu, 1, mimax, mjmax, mkmax));
    require_alloc("p_gpu", new_mat(&p_gpu, 1, mimax, mjmax, mkmax));
    require_alloc("wrk2_gpu", new_mat(&wrk2_gpu, 1, mimax, mjmax, mkmax));
    require_alloc("bnd", new_mat(&bnd, 1, mimax, mjmax, mkmax));

    mat_set_init(&p_init);
    mat_set(&wrk1, 0, 0.0f);
    mat_set(&wrk2_cpu, 0, 0.0f);
    mat_set(&wrk2_gpu, 0, 0.0f);
    mat_set(&bnd, 0, 1.0f);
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
    copy_mat(&p_cpu, &p_init);
    copy_mat(&p_gpu, &p_init);

    MetalContext ctx{};
    if (!setup_metal(&ctx, kMetallibPath)) {
      clear_mat(&bnd);
      clear_mat(&p_gpu);
      clear_mat(&wrk2_gpu);
      clear_mat(&p_cpu);
      clear_mat(&wrk2_cpu);
      clear_mat(&p_init);
      clear_mat(&wrk1);
      clear_mat(&a);
      clear_mat(&b);
      clear_mat(&c);
      return 2;
    }

    const size_t bytes_a = (size_t)a.mnums * (size_t)a.mrows * (size_t)a.mcols * (size_t)a.mdeps * sizeof(float);
    const size_t bytes_b = (size_t)b.mnums * (size_t)b.mrows * (size_t)b.mcols * (size_t)b.mdeps * sizeof(float);
    const size_t bytes_c = (size_t)c.mnums * (size_t)c.mrows * (size_t)c.mcols * (size_t)c.mdeps * sizeof(float);
    const size_t bytes_p = (size_t)p_init.mnums * (size_t)p_init.mrows * (size_t)p_init.mcols * (size_t)p_init.mdeps * sizeof(float);

    id<MTLBuffer> a_buf = make_buffer(ctx.device, bytes_a, a.m);
    id<MTLBuffer> b_buf = make_buffer(ctx.device, bytes_b, b.m);
    id<MTLBuffer> c_buf = make_buffer(ctx.device, bytes_c, c.m);
    id<MTLBuffer> bnd_buf = make_buffer(ctx.device, bytes_p, bnd.m);
    id<MTLBuffer> wrk1_buf = make_buffer(ctx.device, bytes_p, wrk1.m);
    id<MTLBuffer> p_buf = make_buffer(ctx.device, bytes_p, p_gpu.m);
    id<MTLBuffer> wrk2_buf = make_buffer(ctx.device, bytes_p, wrk2_gpu.m);
    require_buffer("a_buf", a_buf);
    require_buffer("b_buf", b_buf);
    require_buffer("c_buf", c_buf);
    require_buffer("bnd_buf", bnd_buf);
    require_buffer("wrk1_buf", wrk1_buf);
    require_buffer("p_buf", p_buf);
    require_buffer("wrk2_buf", wrk2_buf);

    Params params = {
      .mrows = (uint32_t)mimax,
      .mcols = (uint32_t)mjmax,
      .mdeps = (uint32_t)mkmax,
      .imax = (uint32_t)imax,
      .jmax = (uint32_t)jmax,
      .kmax = (uint32_t)kmax,
      .omega = omega,
    };

    const int rehearsal_iterations = 3;
    RunStats gpu_rehearsal = {};
    int tiled_batch_iterations;

    printf("Start rehearsal measurement process.\n");
    printf("Measure candidate tiled batch depths in %d iterations each.\n\n", rehearsal_iterations);

    tiled_batch_iterations = choose_tiled_batch_iterations(&ctx,
                                                           a_buf, b_buf, c_buf,
                                                           p_buf, bnd_buf, wrk1_buf, wrk2_buf,
                                                           &p_init,
                                                           bytes_p,
                                                           params,
                                                           rehearsal_iterations,
                                                           &gpu_rehearsal);

    printf("Selected tiled batch depth: %d\n", tiled_batch_iterations);
    printf("GPU rehearsal MFLOPS: %.6f time(s): %.6f\n\n",
           gpu_rehearsal.mflops, gpu_rehearsal.seconds);

    nn = (int)(target_seconds / (gpu_rehearsal.seconds / (double)rehearsal_iterations));
    if (nn < 1) {
      nn = 1;
    }

    printf("Now, start the actual measurement process.\n");
    printf("The loop will be executed %d times.\n", nn);
    printf("Tiled batch depth for actual run: %d\n", tiled_batch_iterations);
    printf("Target seconds: %.3f\n\n", target_seconds);

    reset_buffer_from_matrix(p_buf, &p_init, bytes_p);
    reset_buffer_from_matrix(wrk2_buf, &p_init, bytes_p);
    RunStats gpu_actual = run_gpu_iterations(&ctx,
                                             a_buf, b_buf, c_buf,
                                             p_buf, bnd_buf, wrk1_buf, wrk2_buf,
                                             params,
                                             nn,
                                             tiled_batch_iterations,
                                             &wrk2_buf);
    gpu_seconds = gpu_actual.seconds;
    gpu_mflops = gpu_actual.mflops;
    copy_buffer_to_matrix(&p_gpu, wrk2_buf, bytes_p);

    cpu0 = second();
    cpu_gosa = jacobi_cpu(nn, &a, &b, &c, &p_cpu, &bnd, &wrk1, &wrk2_cpu);
    cpu1 = second();
    cpu_seconds = cpu1 - cpu0;
    cpu_mflops = mflops(nn, cpu_seconds, fflop(imax, jmax, kmax));

    int diff_i = 0;
    int diff_j = 0;
    int diff_k = 0;
    float max_diff = max_abs_diff(&p_cpu, &p_gpu, mimax, mjmax, mkmax, &diff_i, &diff_j, &diff_k);

    printf("GPU loop executed for %d times\n", nn);
    printf("GPU MFLOPS measured : %.6f\tgpu_seconds : %.6f\n", gpu_mflops, gpu_seconds);
    printf("CPU reference MFLOPS : %.6f\tcpu_seconds : %.6f\n", cpu_mflops, cpu_seconds);
    printf("CPU Gosa : %e\n", cpu_gosa);
    printf("Max abs diff : %e at (%d,%d,%d)\n", max_diff, diff_i, diff_j, diff_k);
    printf("Validation : %s (tolerance=%e)\n", (max_diff <= tolerance) ? "PASS" : "FAIL", tolerance);
    printf("RESULT backend=metal size=%s target_seconds=%.3f loop_count=%d gpu_mflops=%.6f gpu_seconds=%.6f cpu_mflops=%.6f cpu_seconds=%.6f cpu_gosa=%e max_abs_diff=%e\n",
           size, target_seconds, nn, gpu_mflops, gpu_seconds, cpu_mflops, cpu_seconds, cpu_gosa, max_diff);

    destroy_metal(&ctx);
    clear_mat(&bnd);
    clear_mat(&p_gpu);
    clear_mat(&wrk2_gpu);
    clear_mat(&p_cpu);
    clear_mat(&wrk2_cpu);
    clear_mat(&p_init);
    clear_mat(&wrk1);
    clear_mat(&bnd);
    clear_mat(&a);
    clear_mat(&b);
    clear_mat(&c);

    return (max_diff <= tolerance) ? 0 : 3;
  }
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
  mat->mnums = mnums;
  mat->mrows = mrows;
  mat->mcols = mcols;
  mat->mdeps = mdeps;
  mat->m = (float *)malloc((size_t)mnums * (size_t)mrows * (size_t)mcols *
                           (size_t)mdeps * sizeof(float));

  return mat->m != NULL;
}

static void
clear_mat(Matrix *mat)
{
  if (mat->m != NULL) {
    free(mat->m);
  }
  mat->m = NULL;
  mat->mnums = 0;
  mat->mrows = 0;
  mat->mcols = 0;
  mat->mdeps = 0;
}

static void
mat_set(Matrix *mat, int l, float val)
{
  int i, j, k;

  for (i = 0; i < mat->mrows; i++) {
    for (j = 0; j < mat->mcols; j++) {
      for (k = 0; k < mat->mdeps; k++) {
        MR(mat, l, i, j, k) = val;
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

static void
copy_mat(Matrix *dst, const Matrix *src)
{
  size_t bytes = (size_t)src->mnums * (size_t)src->mrows * (size_t)src->mcols *
                 (size_t)src->mdeps * sizeof(float);
  memcpy(dst->m, src->m, bytes);
}

static float
jacobi_cpu(int nn, Matrix *a, Matrix *b, Matrix *c,
           Matrix *p, Matrix *bnd, Matrix *wrk1, Matrix *wrk2)
{
  int i, j, k, n, imax, jmax, kmax;
  float gosa, s0, ss;

  imax = p->mrows - 1;
  jmax = p->mcols - 1;
  kmax = p->mdeps - 1;

  for (n = 0; n < nn; n++) {
    gosa = 0.0f;

    for (i = 1; i < imax; i++) {
      for (j = 1; j < jmax; j++) {
        for (k = 1; k < kmax; k++) {
          s0 = MR(a, 0, i, j, k) * MR(p, 0, i + 1, j, k)
             + MR(a, 1, i, j, k) * MR(p, 0, i, j + 1, k)
             + MR(a, 2, i, j, k) * MR(p, 0, i, j, k + 1)
             + MR(b, 0, i, j, k)
               * (MR(p, 0, i + 1, j + 1, k) - MR(p, 0, i + 1, j - 1, k)
               -  MR(p, 0, i - 1, j + 1, k) + MR(p, 0, i - 1, j - 1, k))
             + MR(b, 1, i, j, k)
               * (MR(p, 0, i, j + 1, k + 1) - MR(p, 0, i, j - 1, k + 1)
               -  MR(p, 0, i, j + 1, k - 1) + MR(p, 0, i, j - 1, k - 1))
             + MR(b, 2, i, j, k)
               * (MR(p, 0, i + 1, j, k + 1) - MR(p, 0, i - 1, j, k + 1)
               -  MR(p, 0, i + 1, j, k - 1) + MR(p, 0, i - 1, j, k - 1))
             + MR(c, 0, i, j, k) * MR(p, 0, i - 1, j, k)
             + MR(c, 1, i, j, k) * MR(p, 0, i, j - 1, k)
             + MR(c, 2, i, j, k) * MR(p, 0, i, j, k - 1)
             + MR(wrk1, 0, i, j, k);

          ss = (s0 * MR(a, 3, i, j, k) - MR(p, 0, i, j, k)) * MR(bnd, 0, i, j, k);

          gosa += ss * ss;
          MR(wrk2, 0, i, j, k) = MR(p, 0, i, j, k) + omega * ss;
        }
      }
    }

    for (i = 1; i < imax; i++) {
      for (j = 1; j < jmax; j++) {
        for (k = 1; k < kmax; k++) {
          MR(p, 0, i, j, k) = MR(wrk2, 0, i, j, k);
        }
      }
    }
  }

  return gosa;
}

static bool
setup_metal(MetalContext *ctx, const char *library_path)
{
  NSError *error = nil;
  ctx->device = MTLCreateSystemDefaultDevice();
  if (ctx->device == nil) {
    fprintf(stderr, "Metal system default device not available.\n");
    return false;
  }

  ctx->queue = [ctx->device newCommandQueue];
  if (ctx->queue == nil) {
    fprintf(stderr, "Failed to create Metal command queue.\n");
    return false;
  }

  NSURL *library_url = [NSURL fileURLWithPath:[NSString stringWithUTF8String:library_path]];
  ctx->library = [ctx->device newLibraryWithURL:library_url error:&error];
  if (ctx->library == nil || error != nil) {
    const char *message = (error != nil) ? [[error localizedDescription] UTF8String] : "unknown error";
    fprintf(stderr, "Failed to load Metal library %s: %s\n", library_path, message);
    return false;
  }

  id<MTLFunction> function = [ctx->library newFunctionWithName:@"himeno_jacobi_tiled"];
  if (function == nil) {
    fprintf(stderr, "Failed to find Metal kernel himeno_jacobi_tiled.\n");
    return false;
  }

  ctx->pipeline = [ctx->device newComputePipelineStateWithFunction:function error:&error];
  if (ctx->pipeline == nil || error != nil) {
    const char *message = (error != nil) ? [[error localizedDescription] UTF8String] : "unknown error";
    fprintf(stderr, "Failed to create compute pipeline: %s\n", message);
    return false;
  }

  return true;
}

static void
destroy_metal(MetalContext *ctx)
{
  ctx->pipeline = nil;
  ctx->library = nil;
  ctx->queue = nil;
  ctx->device = nil;
}

static id<MTLBuffer>
make_buffer(id<MTLDevice> device, size_t bytes, const void *initial)
{
  id<MTLBuffer> buffer = [device newBufferWithLength:bytes options:MTLResourceStorageModeShared];
  if (buffer == nil) {
    return nil;
  }

  if (initial != NULL) {
    memcpy(buffer.contents, initial, bytes);
  }
  return buffer;
}

static void
require_buffer(const char *name, id<MTLBuffer> buffer)
{
  if (buffer != nil) {
    return;
  }

  fprintf(stderr, "Failed to create Metal buffer %s.\n", name);
  exit(4);
}

static int
choose_tiled_batch_iterations(const MetalContext *ctx,
                              id<MTLBuffer> a_buf,
                              id<MTLBuffer> b_buf,
                              id<MTLBuffer> c_buf,
                              id<MTLBuffer> p_buf,
                              id<MTLBuffer> bnd_buf,
                              id<MTLBuffer> wrk1_buf,
                              id<MTLBuffer> wrk2_buf,
                              const Matrix *p_init,
                              size_t bytes_p,
                              const Params &params,
                              int rehearsal_iterations,
                              RunStats *best_stats_out)
{
  RunStats best_stats = {0.0, 0.0f};
  int best_batch_iterations = kDefaultCommandBufferBatchIterations;

  for (size_t idx = 0; idx < sizeof(kRehearsalBatchIterations) / sizeof(kRehearsalBatchIterations[0]); idx++) {
    const int candidate_batch_iterations = kRehearsalBatchIterations[idx];
    RunStats candidate_stats;

    reset_buffer_from_matrix(p_buf, p_init, bytes_p);
    reset_buffer_from_matrix(wrk2_buf, p_init, bytes_p);
    candidate_stats = run_gpu_iterations(ctx,
                                         a_buf, b_buf, c_buf,
                                         p_buf, bnd_buf, wrk1_buf, wrk2_buf,
                                         params,
                                         rehearsal_iterations,
                                         candidate_batch_iterations,
                                         NULL);

    printf("  Candidate tiled batch depth %d: %.6f MFLOPS time(s): %.6f\n",
           candidate_batch_iterations, candidate_stats.mflops, candidate_stats.seconds);

    if (idx == 0 || candidate_stats.mflops > best_stats.mflops) {
      best_stats = candidate_stats;
      best_batch_iterations = candidate_batch_iterations;
    }
  }

  if (best_stats_out != NULL) {
    *best_stats_out = best_stats;
  }

  return best_batch_iterations;
}

static MTLSize
tiled_threadgroup_size(void)
{
  return MTLSizeMake(4, 4, 4);
}

static MTLSize
tiled_threadgroup_count(const Params *params)
{
  const uint32_t tile_i = 4u;
  const uint32_t tile_j = 4u;
  const uint32_t tile_k = 4u;
  const uint32_t interior_i = params->imax - 1u;
  const uint32_t interior_j = params->jmax - 1u;
  const uint32_t interior_k = params->kmax - 1u;

  return MTLSizeMake((interior_i + tile_i - 1u) / tile_i,
                     (interior_j + tile_j - 1u) / tile_j,
                     (interior_k + tile_k - 1u) / tile_k);
}

static RunStats
run_gpu_iterations(const MetalContext *ctx,
                   id<MTLBuffer> a_buf,
                   id<MTLBuffer> b_buf,
                   id<MTLBuffer> c_buf,
                   id<MTLBuffer> p_buf,
                   id<MTLBuffer> bnd_buf,
                   id<MTLBuffer> wrk1_buf,
                   id<MTLBuffer> wrk2_buf,
                   const Params &params,
                   int nn,
                   int command_buffer_batch_iterations,
                   id<MTLBuffer> *final_state_out)
{
  RunStats stats = {0.0, 0.0f};
  MTLSize grid = tiled_threadgroup_count(&params);
  MTLSize tg = tiled_threadgroup_size();
  id<MTLBuffer> src_buf = p_buf;
  id<MTLBuffer> dst_buf = wrk2_buf;
  const int effective_batch_iterations =
      (command_buffer_batch_iterations > 0) ? command_buffer_batch_iterations
                                            : kDefaultCommandBufferBatchIterations;

  double t0 = second();
  for (int remaining = nn; remaining > 0; ) {
    const int batch_iterations = remaining < effective_batch_iterations ? remaining : effective_batch_iterations;
    id<MTLCommandBuffer> cb = [ctx->queue commandBuffer];
    id<MTLComputeCommandEncoder> enc = [cb computeCommandEncoder];
    [enc setComputePipelineState:ctx->pipeline];
    [enc setBuffer:a_buf offset:0 atIndex:0];
    [enc setBuffer:b_buf offset:0 atIndex:1];
    [enc setBuffer:c_buf offset:0 atIndex:2];
    [enc setBuffer:bnd_buf offset:0 atIndex:4];
    [enc setBuffer:wrk1_buf offset:0 atIndex:5];
    [enc setBytes:&params length:sizeof(params) atIndex:7];
    for (int i = 0; i < batch_iterations; i++) {
      [enc setBuffer:src_buf offset:0 atIndex:3];
      [enc setBuffer:dst_buf offset:0 atIndex:6];
      [enc dispatchThreadgroups:grid threadsPerThreadgroup:tg];

      id<MTLBuffer> tmp = src_buf;
      src_buf = dst_buf;
      dst_buf = tmp;
    }
    [enc endEncoding];
    [cb commit];
    [cb waitUntilCompleted];
    remaining -= batch_iterations;
  }
  double t1 = second();

  stats.seconds = t1 - t0;
  stats.mflops = (float)(fflop((int)params.imax, (int)params.jmax, (int)params.kmax) / stats.seconds * 1.0e-6 * (double)nn);
  if (final_state_out != NULL) {
    *final_state_out = src_buf;
  }
  return stats;
}

static void
reset_buffer_from_matrix(id<MTLBuffer> buffer, const Matrix *mat, size_t bytes)
{
  memcpy(buffer.contents, mat->m, bytes);
}

static void
copy_buffer_to_matrix(Matrix *mat, id<MTLBuffer> buffer, size_t bytes)
{
  memcpy(mat->m, buffer.contents, bytes);
}

static float
max_abs_diff(const Matrix *lhs, const Matrix *rhs, int mrows, int mcols, int mdeps,
             int *out_i, int *out_j, int *out_k)
{
  float max_diff = 0.0f;
  int best_i = 0, best_j = 0, best_k = 0;

  for (int i = 0; i < mrows; i++) {
    for (int j = 0; j < mcols; j++) {
      for (int k = 0; k < mdeps; k++) {
        float diff = fabsf(MR(lhs, 0, i, j, k) - MR(rhs, 0, i, j, k));
        if (diff > max_diff) {
          max_diff = diff;
          best_i = i;
          best_j = j;
          best_k = k;
        }
      }
    }
  }

  if (out_i != NULL) {
    *out_i = best_i;
  }
  if (out_j != NULL) {
    *out_j = best_j;
  }
  if (out_k != NULL) {
    *out_k = best_k;
  }
  return max_diff;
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
