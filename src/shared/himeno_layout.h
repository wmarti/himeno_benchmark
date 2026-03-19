#ifndef HIMENO_LAYOUT_H
#define HIMENO_LAYOUT_H

#include <stddef.h>

#define HIMENO_BUFFER_ALIGNMENT_FLOATS 16u
#define HIMENO_COEFF_PACK_FLOATS_PER_CELL 10u

typedef enum {
  HIMENO_STORAGE_REGION_STATE = 0,
  HIMENO_STORAGE_REGION_COEFF = 1
} HimenoStorageRegion;

typedef enum {
  HIMENO_BUFFER_P = 0,
  HIMENO_BUFFER_BND = 1,
  HIMENO_BUFFER_WRK1 = 2,
  HIMENO_BUFFER_WRK2 = 3,
  HIMENO_BUFFER_A = 4,
  HIMENO_BUFFER_B = 5,
  HIMENO_BUFFER_C = 6,
  HIMENO_BUFFER_COEFF_PACK = 7,
  HIMENO_BUFFER_COUNT = 8
} HimenoBufferRole;

typedef struct {
  int mimax;
  int mjmax;
  int mkmax;
  int imax;
  int jmax;
  int kmax;
} HimenoDims;

typedef struct {
  HimenoStorageRegion region;
  size_t offset_floats;
  size_t float_count;
} HimenoBufferSpan;

typedef struct {
  HimenoDims dims;
  size_t state_total_floats;
  size_t coeff_total_floats;
  HimenoBufferSpan buffers[HIMENO_BUFFER_COUNT];
} HimenoLayout;

typedef struct {
  HimenoLayout layout;
  float *state_storage;
  float *coeff_storage;
  float *buffers[HIMENO_BUFFER_COUNT];
} HimenoProblem;

#endif
