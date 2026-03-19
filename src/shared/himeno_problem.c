#include "himeno_problem.h"

#include <stdlib.h>
#include <string.h>

static size_t align_up_size(size_t value, size_t alignment);
static HimenoStorageRegion buffer_region(HimenoBufferRole role);
static int spans_overlap(const HimenoBufferSpan *lhs, const HimenoBufferSpan *rhs);
static const char *buffer_role_name(HimenoBufferRole role);
static const char *storage_region_name(HimenoStorageRegion region);
static float *region_base_mut(HimenoProblem *problem, HimenoStorageRegion region);
static const float *region_base_const(const HimenoProblem *problem, HimenoStorageRegion region);
static void format_failure(char *message, size_t message_size, const char *text);
static int validate_dimensions(const HimenoDims *dims, char *message, size_t message_size);
static int validate_layout(const HimenoLayout *layout, char *message, size_t message_size);

const char *
himeno_size_label(HimenoSize size)
{
  switch (size) {
  case HIMENO_SIZE_XS:
    return "XS";
  case HIMENO_SIZE_S:
    return "S";
  case HIMENO_SIZE_M:
    return "M";
  case HIMENO_SIZE_L:
    return "L";
  case HIMENO_SIZE_XL:
    return "XL";
  }

  return "XS";
}

int
himeno_dims_from_label(const char *label, HimenoDims *dims)
{
  if (label == NULL || dims == NULL) {
    return 0;
  }

  if (strcmp(label, "XS") == 0 || strcmp(label, "xs") == 0) {
    dims->mimax = 32;
    dims->mjmax = 32;
    dims->mkmax = 64;
  } else if (strcmp(label, "S") == 0 || strcmp(label, "s") == 0) {
    dims->mimax = 64;
    dims->mjmax = 64;
    dims->mkmax = 128;
  } else if (strcmp(label, "M") == 0 || strcmp(label, "m") == 0) {
    dims->mimax = 128;
    dims->mjmax = 128;
    dims->mkmax = 256;
  } else if (strcmp(label, "L") == 0 || strcmp(label, "l") == 0) {
    dims->mimax = 256;
    dims->mjmax = 256;
    dims->mkmax = 512;
  } else if (strcmp(label, "XL") == 0 || strcmp(label, "xl") == 0) {
    dims->mimax = 512;
    dims->mjmax = 512;
    dims->mkmax = 1024;
  } else {
    return 0;
  }

  dims->imax = dims->mimax - 1;
  dims->jmax = dims->mjmax - 1;
  dims->kmax = dims->mkmax - 1;
  return 1;
}

size_t
himeno_grid_points(const HimenoDims *dims)
{
  return (size_t)dims->mimax * (size_t)dims->mjmax * (size_t)dims->mkmax;
}

double
himeno_fflop(const HimenoDims *dims)
{
  return (double)(dims->mimax - 2) * (double)(dims->mjmax - 2) *
         (double)(dims->mkmax - 2) * 34.0;
}

void
himeno_layout_init(HimenoLayout *layout, const HimenoDims *dims)
{
  if (layout == NULL || dims == NULL) {
    return;
  }

  size_t state_offset = 0;
  size_t coeff_offset = 0;
  size_t cell_count = himeno_grid_points(dims);
  size_t float_counts[HIMENO_BUFFER_COUNT] = {
    cell_count,
    cell_count,
    cell_count,
    cell_count,
    cell_count * 4u,
    cell_count * 3u,
    cell_count * 3u,
    cell_count * HIMENO_COEFF_PACK_FLOATS_PER_CELL
  };
  size_t i;

  layout->dims = *dims;
  for (i = 0; i < HIMENO_BUFFER_COUNT; i++) {
    HimenoBufferSpan *span = &layout->buffers[i];
    span->region = buffer_region((HimenoBufferRole)i);
    span->float_count = float_counts[i];
    if (span->region == HIMENO_STORAGE_REGION_STATE) {
      state_offset = align_up_size(state_offset, HIMENO_BUFFER_ALIGNMENT_FLOATS);
      span->offset_floats = state_offset;
      state_offset += float_counts[i];
    } else {
      coeff_offset = align_up_size(coeff_offset, HIMENO_BUFFER_ALIGNMENT_FLOATS);
      span->offset_floats = coeff_offset;
      coeff_offset += float_counts[i];
    }
  }
  layout->state_total_floats = align_up_size(state_offset, HIMENO_BUFFER_ALIGNMENT_FLOATS);
  layout->coeff_total_floats = align_up_size(coeff_offset, HIMENO_BUFFER_ALIGNMENT_FLOATS);
}

void
himeno_problem_init(HimenoProblem *problem)
{
  size_t i;

  if (problem == NULL) {
    return;
  }

  memset(problem, 0, sizeof(*problem));
  for (i = 0; i < HIMENO_BUFFER_COUNT; i++) {
    problem->buffers[i] = NULL;
  }
}

int
himeno_problem_alloc(HimenoProblem *problem, const HimenoDims *dims)
{
  HimenoLayout layout;
  size_t state_bytes;
  size_t coeff_bytes;
  size_t alignment_bytes;
  size_t i;

  if (problem == NULL || dims == NULL) {
    return 0;
  }

  himeno_layout_init(&layout, dims);
  alignment_bytes = HIMENO_BUFFER_ALIGNMENT_FLOATS * sizeof(float);
  state_bytes = layout.state_total_floats * sizeof(float);
  coeff_bytes = layout.coeff_total_floats * sizeof(float);
  if (posix_memalign((void **)&problem->state_storage, alignment_bytes, state_bytes) != 0) {
    return 0;
  }
  if (posix_memalign((void **)&problem->coeff_storage, alignment_bytes, coeff_bytes) != 0) {
    free(problem->state_storage);
    himeno_problem_init(problem);
    return 0;
  }
  memset(problem->state_storage, 0, state_bytes);
  memset(problem->coeff_storage, 0, coeff_bytes);

  problem->layout = layout;
  for (i = 0; i < HIMENO_BUFFER_COUNT; i++) {
    const HimenoBufferSpan *span = &layout.buffers[i];
    float *base = (span->region == HIMENO_STORAGE_REGION_STATE) ?
                    problem->state_storage : problem->coeff_storage;
    problem->buffers[i] = base + span->offset_floats;
  }
  return 1;
}

void
himeno_problem_free(HimenoProblem *problem)
{
  if (problem == NULL) {
    return;
  }

  if (problem->state_storage != NULL) {
    free(problem->state_storage);
  }
  if (problem->coeff_storage != NULL) {
    free(problem->coeff_storage);
  }
  himeno_problem_init(problem);
}

float *
himeno_problem_buffer(HimenoProblem *problem, HimenoBufferRole role)
{
  if (problem == NULL || role >= HIMENO_BUFFER_COUNT) {
    return NULL;
  }
  return problem->buffers[role];
}

const float *
himeno_problem_buffer_const(const HimenoProblem *problem, HimenoBufferRole role)
{
  if (problem == NULL || role >= HIMENO_BUFFER_COUNT) {
    return NULL;
  }
  return problem->buffers[role];
}

void
himeno_problem_fill(HimenoProblem *problem)
{
  if (problem == NULL || problem->state_storage == NULL || problem->coeff_storage == NULL) {
    return;
  }

  const HimenoDims *dims = &problem->layout.dims;
  float *state = region_base_mut(problem, HIMENO_STORAGE_REGION_STATE);
  float *coeff = region_base_mut(problem, HIMENO_STORAGE_REGION_COEFF);
  float *p = state + problem->layout.buffers[HIMENO_BUFFER_P].offset_floats;
  float *wrk2 = state + problem->layout.buffers[HIMENO_BUFFER_WRK2].offset_floats;
  float *bnd = coeff + problem->layout.buffers[HIMENO_BUFFER_BND].offset_floats;
  float *wrk1 = coeff + problem->layout.buffers[HIMENO_BUFFER_WRK1].offset_floats;
  float *a = coeff + problem->layout.buffers[HIMENO_BUFFER_A].offset_floats;
  float *b = coeff + problem->layout.buffers[HIMENO_BUFFER_B].offset_floats;
  float *c = coeff + problem->layout.buffers[HIMENO_BUFFER_C].offset_floats;
  float *coeff_pack = coeff + problem->layout.buffers[HIMENO_BUFFER_COEFF_PACK].offset_floats;
  size_t i, j, k;
  size_t cell_count = himeno_grid_points(dims);

  for (i = 0; i < cell_count; i++) {
    bnd[i] = 1.0f;
    wrk1[i] = 0.0f;
    wrk2[i] = 0.0f;
  }

  for (i = 0; i < cell_count * 4u; i++) {
    a[i] = 0.0f;
  }
  for (i = 0; i < cell_count * 3u; i++) {
    b[i] = 0.0f;
    c[i] = 0.0f;
  }

  for (i = 0; i < (size_t)dims->mimax; i++) {
    for (j = 0; j < (size_t)dims->mjmax; j++) {
      for (k = 0; k < (size_t)dims->mkmax; k++) {
        size_t index = (i * (size_t)dims->mjmax + j) * (size_t)dims->mkmax + k;
        p[index] = (float)(i * i) / (float)((dims->mimax - 1) * (dims->mimax - 1));
      }
    }
  }

  for (i = 0; i < cell_count; i++) {
    a[i] = 1.0f;
    a[cell_count + i] = 1.0f;
    a[cell_count * 2u + i] = 1.0f;
    a[cell_count * 3u + i] = 1.0f / 6.0f;
    c[i] = 1.0f;
    c[cell_count + i] = 1.0f;
    c[cell_count * 2u + i] = 1.0f;
    coeff_pack[i * HIMENO_COEFF_PACK_FLOATS_PER_CELL + 0u] = a[i];
    coeff_pack[i * HIMENO_COEFF_PACK_FLOATS_PER_CELL + 1u] = a[cell_count + i];
    coeff_pack[i * HIMENO_COEFF_PACK_FLOATS_PER_CELL + 2u] = a[cell_count * 2u + i];
    coeff_pack[i * HIMENO_COEFF_PACK_FLOATS_PER_CELL + 3u] = a[cell_count * 3u + i];
    coeff_pack[i * HIMENO_COEFF_PACK_FLOATS_PER_CELL + 4u] = b[i];
    coeff_pack[i * HIMENO_COEFF_PACK_FLOATS_PER_CELL + 5u] = b[cell_count + i];
    coeff_pack[i * HIMENO_COEFF_PACK_FLOATS_PER_CELL + 6u] = b[cell_count * 2u + i];
    coeff_pack[i * HIMENO_COEFF_PACK_FLOATS_PER_CELL + 7u] = c[i];
    coeff_pack[i * HIMENO_COEFF_PACK_FLOATS_PER_CELL + 8u] = c[cell_count + i];
    coeff_pack[i * HIMENO_COEFF_PACK_FLOATS_PER_CELL + 9u] = c[cell_count * 2u + i];
  }
}

int
himeno_problem_validate_layout(const HimenoProblem *problem, char *message, size_t message_size)
{
  size_t i;
  size_t alignment_bytes;

  if (problem == NULL) {
    format_failure(message, message_size, "missing problem");
    return 0;
  }
  if (problem->state_storage == NULL) {
    format_failure(message, message_size, "missing mutable state storage");
    return 0;
  }
  if (problem->coeff_storage == NULL) {
    format_failure(message, message_size, "missing coefficient storage");
    return 0;
  }
  alignment_bytes = HIMENO_BUFFER_ALIGNMENT_FLOATS * sizeof(float);
  if ((size_t)problem->state_storage % alignment_bytes != 0u) {
    format_failure(message, message_size, "state storage pointer is not aligned for GPU-friendly buffers");
    return 0;
  }
  if ((size_t)problem->coeff_storage % alignment_bytes != 0u) {
    format_failure(message, message_size, "coefficient storage pointer is not aligned for GPU-friendly buffers");
    return 0;
  }
  for (i = 0; i < HIMENO_BUFFER_COUNT; i++) {
    const HimenoBufferSpan *span = &problem->layout.buffers[i];
    const float *base = region_base_const(problem, span->region);
    if (problem->buffers[i] != base + span->offset_floats) {
      format_failure(message, message_size, "buffer pointer does not match the split shared layout");
      return 0;
    }
  }
  if (problem->layout.state_total_floats == 0u || problem->layout.coeff_total_floats == 0u) {
    format_failure(message, message_size, "storage regions must be non-zero");
    return 0;
  }
  return validate_layout(&problem->layout, message, message_size);
}

void
himeno_problem_print_summary(const HimenoProblem *problem, FILE *out)
{
  size_t i;

  if (problem == NULL || out == NULL) {
    return;
  }
  const HimenoLayout *layout = &problem->layout;

  fprintf(out, "layout: mimax=%d mjmax=%d mkmax=%d state_floats=%zu coeff_floats=%zu\n",
          layout->dims.mimax, layout->dims.mjmax, layout->dims.mkmax,
          layout->state_total_floats, layout->coeff_total_floats);
  for (i = 0; i < HIMENO_BUFFER_COUNT; i++) {
    const HimenoBufferSpan *span = &layout->buffers[i];
    fprintf(out, "  %s %s: offset=%zu floats=%zu bytes=%zu\n",
            storage_region_name(span->region),
            buffer_role_name((HimenoBufferRole)i),
            span->offset_floats,
            span->float_count,
            span->float_count * sizeof(float));
  }
}

static size_t
align_up_size(size_t value, size_t alignment)
{
  return (value + alignment - 1u) / alignment * alignment;
}

static HimenoStorageRegion
buffer_region(HimenoBufferRole role)
{
  switch (role) {
  case HIMENO_BUFFER_P:
  case HIMENO_BUFFER_WRK2:
    return HIMENO_STORAGE_REGION_STATE;
  case HIMENO_BUFFER_BND:
  case HIMENO_BUFFER_WRK1:
  case HIMENO_BUFFER_A:
  case HIMENO_BUFFER_B:
  case HIMENO_BUFFER_C:
  case HIMENO_BUFFER_COEFF_PACK:
    return HIMENO_STORAGE_REGION_COEFF;
  case HIMENO_BUFFER_COUNT:
    break;
  }

  return HIMENO_STORAGE_REGION_STATE;
}

static int
spans_overlap(const HimenoBufferSpan *lhs, const HimenoBufferSpan *rhs)
{
  size_t lhs_end = lhs->offset_floats + lhs->float_count;
  size_t rhs_end = rhs->offset_floats + rhs->float_count;
  return lhs->offset_floats < rhs_end && rhs->offset_floats < lhs_end;
}

static const char *
buffer_role_name(HimenoBufferRole role)
{
  switch (role) {
  case HIMENO_BUFFER_P:
    return "p";
  case HIMENO_BUFFER_BND:
    return "bnd";
  case HIMENO_BUFFER_WRK1:
    return "wrk1";
  case HIMENO_BUFFER_WRK2:
    return "wrk2";
  case HIMENO_BUFFER_A:
    return "a";
  case HIMENO_BUFFER_B:
    return "b";
  case HIMENO_BUFFER_C:
    return "c";
  case HIMENO_BUFFER_COEFF_PACK:
    return "coeff_pack";
  case HIMENO_BUFFER_COUNT:
    break;
  }

  return "?";
}

static const char *
storage_region_name(HimenoStorageRegion region)
{
  switch (region) {
  case HIMENO_STORAGE_REGION_STATE:
    return "state";
  case HIMENO_STORAGE_REGION_COEFF:
    return "coeff";
  }

  return "?";
}

static float *
region_base_mut(HimenoProblem *problem, HimenoStorageRegion region)
{
  switch (region) {
  case HIMENO_STORAGE_REGION_STATE:
    return problem->state_storage;
  case HIMENO_STORAGE_REGION_COEFF:
    return problem->coeff_storage;
  }

  return NULL;
}

static const float *
region_base_const(const HimenoProblem *problem, HimenoStorageRegion region)
{
  switch (region) {
  case HIMENO_STORAGE_REGION_STATE:
    return problem->state_storage;
  case HIMENO_STORAGE_REGION_COEFF:
    return problem->coeff_storage;
  }

  return NULL;
}

static void
format_failure(char *message, size_t message_size, const char *text)
{
  if (message != NULL && message_size > 0u) {
    snprintf(message, message_size, "%s", text);
  }
}

static int
validate_dimensions(const HimenoDims *dims, char *message, size_t message_size)
{
  if (dims == NULL) {
    format_failure(message, message_size, "missing dimensions");
    return 0;
  }
  if (dims->mimax < 2 || dims->mjmax < 2 || dims->mkmax < 2) {
    format_failure(message, message_size, "dimensions must be at least 2 in every axis");
    return 0;
  }
  if (dims->imax != dims->mimax - 1 || dims->jmax != dims->mjmax - 1 ||
      dims->kmax != dims->mkmax - 1) {
    format_failure(message, message_size, "derived dimensions do not match the extents");
    return 0;
  }
  return 1;
}

static int
validate_layout(const HimenoLayout *layout, char *message, size_t message_size)
{
  size_t i;
  size_t j;
  size_t region_totals[2] = {
    layout->state_total_floats,
    layout->coeff_total_floats
  };

  if (!validate_dimensions(&layout->dims, message, message_size)) {
    return 0;
  }

  for (i = 0; i < HIMENO_BUFFER_COUNT; i++) {
    if (layout->buffers[i].float_count == 0u) {
      format_failure(message, message_size, "buffer spans must be non-empty");
      return 0;
    }
    if (layout->buffers[i].region > HIMENO_STORAGE_REGION_COEFF) {
      format_failure(message, message_size, "buffer span has an invalid storage region");
      return 0;
    }
  }

  for (i = 0; i < HIMENO_BUFFER_COUNT; i++) {
    const HimenoBufferSpan *span = &layout->buffers[i];
    if (span->offset_floats % HIMENO_BUFFER_ALIGNMENT_FLOATS != 0u) {
      format_failure(message, message_size, "buffer offsets must be aligned");
      return 0;
    }
    if (span->offset_floats + span->float_count > region_totals[span->region]) {
      format_failure(message, message_size, "buffer span exceeds its storage region");
      return 0;
    }
    for (j = i + 1; j < HIMENO_BUFFER_COUNT; j++) {
      if (layout->buffers[j].region == span->region &&
          spans_overlap(span, &layout->buffers[j])) {
        format_failure(message, message_size, "buffer spans overlap");
        return 0;
      }
    }
  }

  if (layout->state_total_floats == 0u || layout->coeff_total_floats == 0u) {
    format_failure(message, message_size, "storage regions must be non-zero");
    return 0;
  }

  return 1;
}
