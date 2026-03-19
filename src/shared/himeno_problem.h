#ifndef HIMENO_PROBLEM_H
#define HIMENO_PROBLEM_H

#include "himeno_layout.h"

#include <stdio.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
  HIMENO_SIZE_XS = 0,
  HIMENO_SIZE_S = 1,
  HIMENO_SIZE_M = 2,
  HIMENO_SIZE_L = 3,
  HIMENO_SIZE_XL = 4
} HimenoSize;

const char *himeno_size_label(HimenoSize size);
int himeno_dims_from_label(const char *label, HimenoDims *dims);
size_t himeno_grid_points(const HimenoDims *dims);
double himeno_fflop(const HimenoDims *dims);

void himeno_layout_init(HimenoLayout *layout, const HimenoDims *dims);
void himeno_problem_init(HimenoProblem *problem);
int himeno_problem_alloc(HimenoProblem *problem, const HimenoDims *dims);
void himeno_problem_free(HimenoProblem *problem);
float *himeno_problem_buffer(HimenoProblem *problem, HimenoBufferRole role);
const float *himeno_problem_buffer_const(const HimenoProblem *problem, HimenoBufferRole role);
void himeno_problem_fill(HimenoProblem *problem);
int himeno_problem_validate_layout(const HimenoProblem *problem, char *message, size_t message_size);
void himeno_problem_print_summary(const HimenoProblem *problem, FILE *out);

#ifdef __cplusplus
}
#endif

#endif
