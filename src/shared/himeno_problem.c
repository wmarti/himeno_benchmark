#include "himeno_problem.h"

#include <stdlib.h>
#include <string.h>

static size_t align_up_size(size_t value, size_t alignment);
static int spans_overlap(const HimenoBufferSpan *lhs, const HimenoBufferSpan *rhs);
static const char *buffer_role_name(HimenoBufferRole role);
static int role_is_coeff(HimenoBufferRole role);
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

  size_t offset = 0;
  size_t cell_count = himeno_grid_points(dims);
  size_t state_counts[4] = {
    cell_count,
    cell_count,
    cell_count,
    cell_count,
  };
  size_t coeff_counts[3] = {
    cell_count * 4u,
    cell_count * 3u,
    cell_count * 3u
  };
  size_t i;

  layout->dims = *dims;
  for (i = 0; i < 4u; i++) {
    offset = align_up_size(offset, HIMENO_BUFFER_ALIGNMENT_FLOATS);
    layout->buffers[i].offset_floats = offset;
    layout->buffers[i].float_count = state_counts[i];
    offset += state_counts[i];
  }
  layout->state_floats = align_up_size(offset, HIMENO_BUFFER_ALIGNMENT_FLOATS);

  offset = 0;
  for (i = 0; i < 3u; i++) {
    offset = align_up_size(offset, HIMENO_BUFFER_ALIGNMENT_FLOATS);
    layout->buffers[HIMENO_BUFFER_A + i].offset_floats = offset;
    layout->buffers[HIMENO_BUFFER_A + i].float_count = coeff_counts[i];
    offset += coeff_counts[i];
  }
  layout->coeff_floats = align_up_size(offset, HIMENO_BUFFER_ALIGNMENT_FLOATS);
  layout->total_floats = layout->state_floats + layout->coeff_floats;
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
  size_t bytes;
  size_t alignment_bytes;
  size_t i;

  if (problem == NULL || dims == NULL) {
    return 0;
  }

  himeno_layout_init(&layout, dims);
  bytes = layout.total_floats * sizeof(float);
  alignment_bytes = HIMENO_BUFFER_ALIGNMENT_FLOATS * sizeof(float);
  if (posix_memalign((void **)&problem->storage, alignment_bytes, bytes) != 0) {
    return 0;
  }
  memset(problem->storage, 0, bytes);

  problem->layout = layout;
  problem->state_storage = problem->storage;
  problem->coeff_storage = problem->storage + layout.state_floats;
  for (i = 0; i < HIMENO_BUFFER_COUNT; i++) {
    if (role_is_coeff((HimenoBufferRole)i)) {
      problem->buffers[i] = problem->coeff_storage + layout.buffers[i].offset_floats;
    } else {
      problem->buffers[i] = problem->state_storage + layout.buffers[i].offset_floats;
    }
  }
  return 1;
}

void
himeno_problem_free(HimenoProblem *problem)
{
  if (problem == NULL) {
    return;
  }

  if (problem->storage != NULL) {
    free(problem->storage);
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
  if (problem == NULL || problem->storage == NULL) {
    return;
  }

  const HimenoDims *dims = &problem->layout.dims;
  float *p = problem->buffers[HIMENO_BUFFER_P];
  float *bnd = problem->buffers[HIMENO_BUFFER_BND];
  float *wrk1 = problem->buffers[HIMENO_BUFFER_WRK1];
  float *wrk2 = problem->buffers[HIMENO_BUFFER_WRK2];
  float *a = problem->buffers[HIMENO_BUFFER_A];
  float *b = problem->buffers[HIMENO_BUFFER_B];
  float *c = problem->buffers[HIMENO_BUFFER_C];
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
  if (problem->storage == NULL) {
    format_failure(message, message_size, "missing backing storage");
    return 0;
  }
  alignment_bytes = HIMENO_BUFFER_ALIGNMENT_FLOATS * sizeof(float);
  if ((size_t)problem->storage % alignment_bytes != 0u) {
    format_failure(message, message_size, "storage pointer is not aligned for GPU-friendly buffers");
    return 0;
  }
  if (problem->state_storage != problem->storage) {
    format_failure(message, message_size, "mutable storage does not match the allocation base");
    return 0;
  }
  if (problem->coeff_storage != problem->storage + problem->layout.state_floats) {
    format_failure(message, message_size, "coefficient storage does not start after mutable storage");
    return 0;
  }
  for (i = 0; i < HIMENO_BUFFER_COUNT; i++) {
    if (role_is_coeff((HimenoBufferRole)i)) {
      if (problem->buffers[i] != problem->coeff_storage + problem->layout.buffers[i].offset_floats) {
        format_failure(message, message_size, "coefficient buffer pointer does not match the shared layout");
        return 0;
      }
    } else if (problem->buffers[i] != problem->state_storage + problem->layout.buffers[i].offset_floats) {
      format_failure(message, message_size, "mutable buffer pointer does not match the shared layout");
      return 0;
    }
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

  fprintf(out, "layout: mimax=%d mjmax=%d mkmax=%d state_floats=%zu coeff_floats=%zu total_floats=%zu\n",
          layout->dims.mimax, layout->dims.mjmax, layout->dims.mkmax,
          layout->state_floats, layout->coeff_floats,
          layout->total_floats);
  fprintf(out, "  mutable storage:\n");
  for (i = 0; i < 4u; i++) {
    fprintf(out, "    %s: offset=%zu floats=%zu bytes=%zu\n",
            buffer_role_name((HimenoBufferRole)i),
            layout->buffers[i].offset_floats,
            layout->buffers[i].float_count,
            layout->buffers[i].float_count * sizeof(float));
  }
  fprintf(out, "  coefficient storage:\n");
  for (i = 0; i < 3u; i++) {
    size_t role = HIMENO_BUFFER_A + i;
    fprintf(out, "    %s: offset=%zu floats=%zu bytes=%zu\n",
            buffer_role_name((HimenoBufferRole)role),
            layout->buffers[role].offset_floats,
            layout->buffers[role].float_count,
            layout->buffers[role].float_count * sizeof(float));
  }
}

static size_t
align_up_size(size_t value, size_t alignment)
{
  return (value + alignment - 1u) / alignment * alignment;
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
  case HIMENO_BUFFER_COUNT:
    break;
  }

  return "?";
}

static int
role_is_coeff(HimenoBufferRole role)
{
  return role >= HIMENO_BUFFER_A;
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

  if (!validate_dimensions(&layout->dims, message, message_size)) {
    return 0;
  }

  if (layout->state_floats == 0u || layout->coeff_floats == 0u) {
    format_failure(message, message_size, "storage groups must be non-empty");
    return 0;
  }
  if (layout->state_floats + layout->coeff_floats != layout->total_floats) {
    format_failure(message, message_size, "storage groups must sum to the total span");
    return 0;
  }

  for (i = 0; i < 4u; i++) {
    if (layout->buffers[i].float_count == 0u) {
      format_failure(message, message_size, "buffer spans must be non-empty");
      return 0;
    }
  }
  for (i = 0; i < 3u; i++) {
    size_t role = HIMENO_BUFFER_A + i;
    if (layout->buffers[role].float_count == 0u) {
      format_failure(message, message_size, "buffer spans must be non-empty");
      return 0;
    }
  }

  for (i = 0; i < 4u; i++) {
    if (layout->buffers[i].offset_floats % HIMENO_BUFFER_ALIGNMENT_FLOATS != 0u) {
      format_failure(message, message_size, "buffer offsets must be aligned");
      return 0;
    }
    if (layout->buffers[i].offset_floats + layout->buffers[i].float_count > layout->state_floats) {
      format_failure(message, message_size, "mutable buffer span exceeds mutable storage");
      return 0;
    }
    for (j = i + 1; j < 4u; j++) {
      if (spans_overlap(&layout->buffers[i], &layout->buffers[j])) {
        format_failure(message, message_size, "mutable buffer spans overlap");
        return 0;
      }
    }
  }

  for (i = 0; i < 3u; i++) {
    size_t role = HIMENO_BUFFER_A + i;
    if (layout->buffers[role].offset_floats % HIMENO_BUFFER_ALIGNMENT_FLOATS != 0u) {
      format_failure(message, message_size, "buffer offsets must be aligned");
      return 0;
    }
    if (layout->buffers[role].offset_floats + layout->buffers[role].float_count > layout->coeff_floats) {
      format_failure(message, message_size, "buffer span exceeds coefficient storage");
      return 0;
    }
    for (j = i + 1; j < 3u; j++) {
      size_t rhs_role = HIMENO_BUFFER_A + j;
      if (spans_overlap(&layout->buffers[role], &layout->buffers[rhs_role])) {
        format_failure(message, message_size, "buffer spans overlap");
        return 0;
      }
    }
  }

  return 1;
}
