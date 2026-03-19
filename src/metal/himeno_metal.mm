#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

extern "C" {
#include "../shared/himeno_problem.h"
}

#include <errno.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>

#define DEFAULT_TARGET_SECONDS 60.0
#define DEFAULT_TOLERANCE 1.0e-4f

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

typedef struct {
  uint32_t mimax;
  uint32_t mjmax;
  uint32_t mkmax;
  uint32_t imax;
  uint32_t jmax;
  uint32_t kmax;
  float omega;
} Params;

static float omega = 0.8f;
static const char *kMetallibPath = "build/himeno_kernels.metallib";

static void print_usage(const char *argv0);
static double read_target_seconds(int argc, char *argv[]);
static double second(void);
static bool setup_metal(MetalContext *ctx, const char *library_path);
static void destroy_metal(MetalContext *ctx);
static id<MTLBuffer> wrap_problem_region(id<MTLDevice> device, float *storage, size_t bytes);
static id<MTLBuffer> upload_private_buffer(id<MTLDevice> device,
                                           id<MTLCommandQueue> queue,
                                           const char *name,
                                           const float *storage,
                                           size_t bytes);
static void download_private_buffer(id<MTLCommandQueue> queue,
                                    const char *name,
                                    id<MTLBuffer> source,
                                    id<MTLBuffer> target,
                                    size_t source_offset,
                                    size_t target_offset,
                                    size_t bytes);
static void require_buffer(const char *name, id<MTLBuffer> buffer);
static MTLSize choose_threadgroup_size(id<MTLComputePipelineState> pipeline);
static RunStats run_gpu_iterations(const MetalContext *ctx,
                                   HimenoProblem *problem,
                                   id<MTLBuffer> state_buffer,
                                   id<MTLBuffer> coeff_buffer,
                                   id<MTLBuffer> bnd_buffer,
                                   id<MTLBuffer> wrk1_buffer,
                                   const HimenoDims *dims,
                                   const Params *params,
                                   int nn);
static float jacobi_cpu(int nn,
                        const HimenoDims *dims,
                        const float *a,
                        const float *b,
                        const float *c,
                        float *p,
                        const float *bnd,
                        const float *wrk1,
                        float *wrk2);
static size_t index_3d(const HimenoDims *dims, int i, int j, int k);
static float max_abs_diff(const float *lhs, const float *rhs, const HimenoDims *dims,
                          int *out_i, int *out_j, int *out_k);
static size_t problem_state_bytes(const HimenoProblem *problem);
static size_t role_offset_bytes(const HimenoProblem *problem, HimenoBufferRole role);
static void copy_problem_state(HimenoProblem *dst, const HimenoProblem *src);

int
main(int argc, char *argv[])
{
  @autoreleasepool {
    HimenoDims dims;
    HimenoProblem gpu_problem;
    HimenoProblem cpu_problem;
    MetalContext ctx = { nil, nil, nil, nil };
    id<MTLBuffer> state_buffer = nil;
    id<MTLBuffer> coeff_buffer = nil;
    id<MTLBuffer> bnd_buffer = nil;
    id<MTLBuffer> wrk1_buffer = nil;
    char size[10];
    char layout_message[128];
    double target_seconds;
    double cpu0;
    double cpu1;
    double cpu_seconds;
    double gpu_seconds;
    double cpu_mflops;
    double gpu_mflops;
    double flop;
    float cpu_gosa;
    float max_diff;
    float tolerance = DEFAULT_TOLERANCE;
    int diff_i = 0;
    int diff_j = 0;
    int diff_k = 0;
    int nn;
    int exit_code = 0;
    Params params;
    RunStats rehearsal;
    RunStats actual;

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

    himeno_problem_init(&gpu_problem);
    himeno_problem_init(&cpu_problem);
    if (!himeno_problem_alloc(&gpu_problem, &dims) ||
        !himeno_problem_alloc(&cpu_problem, &dims)) {
      fprintf(stderr, "Failed to allocate Himeno problem storage.\n");
      exit_code = 3;
      goto cleanup;
    }

    himeno_problem_fill(&gpu_problem);
    himeno_problem_fill(&cpu_problem);

    if (!himeno_problem_validate_layout(&gpu_problem, layout_message, sizeof(layout_message))) {
      fprintf(stderr, "Invalid GPU layout: %s\n", layout_message);
      exit_code = 4;
      goto cleanup;
    }
    if (!himeno_problem_validate_layout(&cpu_problem, layout_message, sizeof(layout_message))) {
      fprintf(stderr, "Invalid CPU layout: %s\n", layout_message);
      exit_code = 4;
      goto cleanup;
    }

    printf("mimax = %d mjmax = %d mkmax = %d\n", dims.mimax, dims.mjmax, dims.mkmax);
    printf("imax = %d jmax = %d kmax = %d\n", dims.imax, dims.jmax, dims.kmax);
    himeno_problem_print_summary(&gpu_problem, stdout);

    if (!setup_metal(&ctx, kMetallibPath)) {
      exit_code = 2;
      goto cleanup;
    }

    state_buffer = wrap_problem_region(ctx.device, gpu_problem.state_storage, problem_state_bytes(&gpu_problem));
    coeff_buffer = upload_private_buffer(ctx.device,
                                         ctx.queue,
                                         "coeff_buffer",
                                         gpu_problem.coeff_storage + gpu_problem.layout.buffers[HIMENO_BUFFER_COEFF_PACK].offset_floats,
                                         gpu_problem.layout.buffers[HIMENO_BUFFER_COEFF_PACK].float_count * sizeof(float));
    bnd_buffer = upload_private_buffer(ctx.device,
                                       ctx.queue,
                                       "bnd_buffer",
                                       gpu_problem.state_storage + gpu_problem.layout.buffers[HIMENO_BUFFER_BND].offset_floats,
                                       gpu_problem.layout.buffers[HIMENO_BUFFER_BND].float_count * sizeof(float));
    wrk1_buffer = upload_private_buffer(ctx.device,
                                        ctx.queue,
                                        "wrk1_buffer",
                                        gpu_problem.state_storage + gpu_problem.layout.buffers[HIMENO_BUFFER_WRK1].offset_floats,
                                        gpu_problem.layout.buffers[HIMENO_BUFFER_WRK1].float_count * sizeof(float));
    require_buffer("state_buffer", state_buffer);
    require_buffer("coeff_buffer", coeff_buffer);
    require_buffer("bnd_buffer", bnd_buffer);
    require_buffer("wrk1_buffer", wrk1_buffer);

    params.mimax = (uint32_t)dims.mimax;
    params.mjmax = (uint32_t)dims.mjmax;
    params.mkmax = (uint32_t)dims.mkmax;
    params.imax = (uint32_t)dims.imax;
    params.jmax = (uint32_t)dims.jmax;
    params.kmax = (uint32_t)dims.kmax;
    params.omega = omega;

    printf("Start rehearsal measurement process.\n");
    printf("Measure the performance in 3 times.\n\n");

    copy_problem_state(&gpu_problem, &cpu_problem);
    rehearsal = run_gpu_iterations(&ctx, &gpu_problem, state_buffer, coeff_buffer, bnd_buffer, wrk1_buffer, &dims, &params, 3);
    printf("GPU rehearsal MFLOPS: %.6f time(s): %.6f\n\n",
           rehearsal.mflops, rehearsal.seconds);

    nn = (int)(target_seconds / (rehearsal.seconds / 3.0));
    if (nn < 1) {
      nn = 1;
    }

    printf("Now, start the actual measurement process.\n");
    printf("The loop will be executed %d times.\n", nn);
    printf("Target seconds: %.3f\n\n", target_seconds);

    copy_problem_state(&gpu_problem, &cpu_problem);
    actual = run_gpu_iterations(&ctx, &gpu_problem, state_buffer, coeff_buffer, bnd_buffer, wrk1_buffer, &dims, &params, nn);
    gpu_seconds = actual.seconds;
    gpu_mflops = actual.mflops;

    cpu0 = second();
    cpu_gosa = jacobi_cpu(nn,
                          &dims,
                          himeno_problem_buffer(&cpu_problem, HIMENO_BUFFER_A),
                          himeno_problem_buffer(&cpu_problem, HIMENO_BUFFER_B),
                          himeno_problem_buffer(&cpu_problem, HIMENO_BUFFER_C),
                          himeno_problem_buffer(&cpu_problem, HIMENO_BUFFER_P),
                          himeno_problem_buffer_const(&cpu_problem, HIMENO_BUFFER_BND),
                          himeno_problem_buffer_const(&cpu_problem, HIMENO_BUFFER_WRK1),
                          himeno_problem_buffer(&cpu_problem, HIMENO_BUFFER_WRK2));
    cpu1 = second();
    cpu_seconds = cpu1 - cpu0;
    flop = himeno_fflop(&dims);
    cpu_mflops = flop / cpu_seconds * 1.0e-6 * (double)nn;

    max_diff = max_abs_diff(himeno_problem_buffer_const(&cpu_problem, HIMENO_BUFFER_P),
                            himeno_problem_buffer_const(&gpu_problem, HIMENO_BUFFER_P),
                            &dims,
                            &diff_i,
                            &diff_j,
                            &diff_k);

    printf("GPU loop executed for %d times\n", nn);
    printf("GPU MFLOPS measured : %.6f\tgpu_seconds : %.6f\n", gpu_mflops, gpu_seconds);
    printf("CPU reference MFLOPS : %.6f\tcpu_seconds : %.6f\n", cpu_mflops, cpu_seconds);
    printf("CPU Gosa : %e\n", cpu_gosa);
    printf("Max abs diff : %e at (%d,%d,%d)\n", max_diff, diff_i, diff_j, diff_k);
    printf("Validation : %s (tolerance=%e)\n", (max_diff <= tolerance) ? "PASS" : "FAIL", tolerance);
    printf("RESULT backend=metal size=%s target_seconds=%.3f loop_count=%d gpu_mflops=%.6f gpu_seconds=%.6f cpu_mflops=%.6f cpu_seconds=%.6f cpu_gosa=%e max_abs_diff=%e\n",
           size, target_seconds, nn, gpu_mflops, gpu_seconds, cpu_mflops, cpu_seconds, cpu_gosa, max_diff);

    if (max_diff > tolerance) {
      exit_code = 3;
    }

  cleanup:
    state_buffer = nil;
    coeff_buffer = nil;
    bnd_buffer = nil;
    wrk1_buffer = nil;
    destroy_metal(&ctx);
    himeno_problem_free(&cpu_problem);
    himeno_problem_free(&gpu_problem);
    return exit_code;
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

  id<MTLFunction> function = [ctx->library newFunctionWithName:@"himeno_jacobi"];
  if (function == nil) {
    fprintf(stderr, "Failed to find Metal kernel himeno_jacobi.\n");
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
wrap_problem_region(id<MTLDevice> device, float *storage, size_t bytes)
{
  return [device newBufferWithBytesNoCopy:storage
                                   length:bytes
                                  options:MTLResourceStorageModeShared
                              deallocator:nil];
}

static id<MTLBuffer>
upload_private_buffer(id<MTLDevice> device,
                      id<MTLCommandQueue> queue,
                      const char *name,
                      const float *storage,
                      size_t bytes)
{
  id<MTLBuffer> source = [device newBufferWithBytesNoCopy:(void *)storage
                                                   length:bytes
                                                  options:MTLResourceStorageModeShared
                                              deallocator:nil];
  id<MTLBuffer> target = [device newBufferWithLength:bytes options:MTLResourceStorageModePrivate];
  id<MTLCommandBuffer> cb;
  id<MTLBlitCommandEncoder> blit;

  require_buffer("private_upload_source", source);
  require_buffer(name, target);

  cb = [queue commandBuffer];
  if (cb == nil) {
    fprintf(stderr, "Failed to create command buffer for %s upload.\n", name);
    exit(4);
  }

  blit = [cb blitCommandEncoder];
  if (blit == nil) {
    fprintf(stderr, "Failed to create blit encoder for %s upload.\n", name);
    exit(4);
  }

  [blit copyFromBuffer:source sourceOffset:0 toBuffer:target destinationOffset:0 size:bytes];
  [blit endEncoding];
  [cb commit];
  [cb waitUntilCompleted];

  if (cb.status != MTLCommandBufferStatusCompleted) {
    const char *message = (cb.error != nil) ? [[cb.error localizedDescription] UTF8String] : "unknown error";
    fprintf(stderr, "Failed to upload %s into private storage: %s\n", name, message);
    exit(4);
  }

  return target;
}

static void
download_private_buffer(id<MTLCommandQueue> queue,
                        const char *name,
                        id<MTLBuffer> source,
                        id<MTLBuffer> target,
                        size_t source_offset,
                        size_t target_offset,
                        size_t bytes)
{
  id<MTLCommandBuffer> cb;
  id<MTLBlitCommandEncoder> blit;

  require_buffer(name, source);
  require_buffer("private_download_target", target);

  cb = [queue commandBuffer];
  if (cb == nil) {
    fprintf(stderr, "Failed to create command buffer for %s download.\n", name);
    exit(4);
  }

  blit = [cb blitCommandEncoder];
  if (blit == nil) {
    fprintf(stderr, "Failed to create blit encoder for %s download.\n", name);
    exit(4);
  }

  [blit copyFromBuffer:source sourceOffset:source_offset toBuffer:target destinationOffset:target_offset size:bytes];
  [blit endEncoding];
  [cb commit];
  [cb waitUntilCompleted];

  if (cb.status != MTLCommandBufferStatusCompleted) {
    const char *message = (cb.error != nil) ? [[cb.error localizedDescription] UTF8String] : "unknown error";
    fprintf(stderr, "Failed to download %s from private storage: %s\n", name, message);
    exit(4);
  }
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

static MTLSize
choose_threadgroup_size(id<MTLComputePipelineState> pipeline)
{
  NSUInteger max_threads = pipeline.maxTotalThreadsPerThreadgroup;
  if (max_threads >= 64) {
    return MTLSizeMake(8, 8, 1);
  }
  if (max_threads >= 32) {
    return MTLSizeMake(8, 4, 1);
  }
  return MTLSizeMake(4, 4, 1);
}

static RunStats
run_gpu_iterations(const MetalContext *ctx,
                   HimenoProblem *problem,
                   id<MTLBuffer> state_buffer,
                   id<MTLBuffer> coeff_buffer,
                   id<MTLBuffer> bnd_buffer,
                   id<MTLBuffer> wrk1_buffer,
                   const HimenoDims *dims,
                   const Params *params,
                   int nn)
{
  RunStats stats = {0.0, 0.0f};
  MTLSize grid = MTLSizeMake((NSUInteger)(dims->imax - 1), (NSUInteger)(dims->jmax - 1), (NSUInteger)(dims->kmax - 1));
  MTLSize tg = choose_threadgroup_size(ctx->pipeline);
  id<MTLBuffer> p_buffer;
  id<MTLBuffer> wrk2_buffer;
  size_t p_bytes = problem->layout.buffers[HIMENO_BUFFER_P].float_count * sizeof(float);
  size_t p_offset = role_offset_bytes(problem, HIMENO_BUFFER_P);

  p_buffer = upload_private_buffer(ctx->device,
                                   ctx->queue,
                                   "p_buffer",
                                   himeno_problem_buffer_const(problem, HIMENO_BUFFER_P),
                                   p_bytes);
  wrk2_buffer = upload_private_buffer(ctx->device,
                                      ctx->queue,
                                      "wrk2_buffer",
                                      himeno_problem_buffer_const(problem, HIMENO_BUFFER_P),
                                      p_bytes);
  require_buffer("p_buffer", p_buffer);
  require_buffer("wrk2_buffer", wrk2_buffer);

  double t0 = second();

  for (int n = 0; n < nn; n++) {
    id<MTLCommandBuffer> cb = [ctx->queue commandBuffer];
    id<MTLComputeCommandEncoder> enc = [cb computeCommandEncoder];
    [enc setComputePipelineState:ctx->pipeline];
    [enc setBuffer:coeff_buffer offset:0 atIndex:0];
    [enc setBuffer:p_buffer offset:0 atIndex:1];
    [enc setBuffer:bnd_buffer offset:0 atIndex:2];
    [enc setBuffer:wrk1_buffer offset:0 atIndex:3];
    [enc setBuffer:wrk2_buffer offset:0 atIndex:4];
    [enc setBytes:params length:sizeof(*params) atIndex:5];
    [enc dispatchThreads:grid threadsPerThreadgroup:tg];
    [enc endEncoding];
    [cb commit];
    [cb waitUntilCompleted];

    id<MTLBuffer> tmp = p_buffer;
    p_buffer = wrk2_buffer;
    wrk2_buffer = tmp;
  }

  double t1 = second();
  download_private_buffer(ctx->queue,
                          "p_buffer",
                          p_buffer,
                          state_buffer,
                          0,
                          p_offset,
                          p_bytes);
  stats.seconds = t1 - t0;
  stats.mflops = (float)(himeno_fflop(dims) / stats.seconds * 1.0e-6 * (double)nn);
  return stats;
}

static float
jacobi_cpu(int nn,
           const HimenoDims *dims,
           const float *a,
           const float *b,
           const float *c,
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
  size_t cell_count;
  const float *a0;
  const float *a1;
  const float *a2;
  const float *a3;
  const float *b0;
  const float *b1;
  const float *b2;
  const float *c0;
  const float *c1;
  const float *c2;

  cell_count = himeno_grid_points(dims);
  a0 = a;
  a1 = a + cell_count;
  a2 = a + cell_count * 2u;
  a3 = a + cell_count * 3u;
  b0 = b;
  b1 = b + cell_count;
  b2 = b + cell_count * 2u;
  c0 = c;
  c1 = c + cell_count;
  c2 = c + cell_count * 2u;

  for (n = 0; n < nn; n++) {
    gosa = 0.0f;

    for (i = 1; i < dims->imax; i++) {
      for (j = 1; j < dims->jmax; j++) {
        for (k = 1; k < dims->kmax; k++) {
          size_t center = index_3d(dims, i, j, k);
          s0 = a0[center] * p[index_3d(dims, i + 1, j, k)]
             + a1[center] * p[index_3d(dims, i, j + 1, k)]
             + a2[center] * p[index_3d(dims, i, j, k + 1)]
             + b0[center]
               * (p[index_3d(dims, i + 1, j + 1, k)] - p[index_3d(dims, i + 1, j - 1, k)]
               -  p[index_3d(dims, i - 1, j + 1, k)] + p[index_3d(dims, i - 1, j - 1, k)])
             + b1[center]
               * (p[index_3d(dims, i, j + 1, k + 1)] - p[index_3d(dims, i, j - 1, k + 1)]
               -  p[index_3d(dims, i, j + 1, k - 1)] + p[index_3d(dims, i, j - 1, k - 1)])
             + b2[center]
               * (p[index_3d(dims, i + 1, j, k + 1)] - p[index_3d(dims, i - 1, j, k + 1)]
               -  p[index_3d(dims, i + 1, j, k - 1)] + p[index_3d(dims, i - 1, j, k - 1)])
             + c0[center] * p[index_3d(dims, i - 1, j, k)]
             + c1[center] * p[index_3d(dims, i, j - 1, k)]
             + c2[center] * p[index_3d(dims, i, j, k - 1)]
             + wrk1[center];

          ss = (s0 * a3[center] - p[center]) * bnd[center];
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

static size_t
index_3d(const HimenoDims *dims, int i, int j, int k)
{
  return (((size_t)i * (size_t)dims->mjmax) + (size_t)j) * (size_t)dims->mkmax + (size_t)k;
}

static float
max_abs_diff(const float *lhs, const float *rhs, const HimenoDims *dims,
             int *out_i, int *out_j, int *out_k)
{
  float max_diff = 0.0f;
  int best_i = 0;
  int best_j = 0;
  int best_k = 0;

  for (int i = 0; i < dims->mimax; i++) {
    for (int j = 0; j < dims->mjmax; j++) {
      for (int k = 0; k < dims->mkmax; k++) {
        size_t center = index_3d(dims, i, j, k);
        float diff = fabsf(lhs[center] - rhs[center]);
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

static size_t
problem_state_bytes(const HimenoProblem *problem)
{
  return problem->layout.state_total_floats * sizeof(float);
}

static size_t
role_offset_bytes(const HimenoProblem *problem, HimenoBufferRole role)
{
  return problem->layout.buffers[role].offset_floats * sizeof(float);
}

static void
copy_problem_state(HimenoProblem *dst, const HimenoProblem *src)
{
  memcpy(dst->state_storage, src->state_storage, problem_state_bytes(src));
}
