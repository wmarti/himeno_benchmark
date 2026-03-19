#include <metal_stdlib>
using namespace metal;

struct Params {
  uint mrows;
  uint mcols;
  uint mdeps;
  uint imax;
  uint jmax;
  uint kmax;
  float omega;
};

inline uint idx1(uint i, uint j, uint k, constant Params &params)
{
  return ((i * params.mcols) + j) * params.mdeps + k;
}

inline uint idx4(uint n, uint i, uint j, uint k, constant Params &params)
{
  return (((n * params.mrows) + i) * params.mcols + j) * params.mdeps + k;
}

kernel void himeno_jacobi(device const float *a [[buffer(0)]],
                          device const float *b [[buffer(1)]],
                          device const float *c [[buffer(2)]],
                          device const float *p [[buffer(3)]],
                          device const float *bnd [[buffer(4)]],
                          device const float *wrk1 [[buffer(5)]],
                          device float *wrk2 [[buffer(6)]],
                          constant Params &params [[buffer(7)]],
                          uint3 gid [[thread_position_in_grid]])
{
  uint i = gid.x + 1;
  uint j = gid.y + 1;
  uint k = gid.z + 1;

  if (i >= params.imax || j >= params.jmax || k >= params.kmax) {
    return;
  }

  const uint center = idx1(i, j, k, params);
  const float s0 =
      a[idx4(0, i, j, k, params)] * p[idx1(i + 1, j, k, params)]
    + a[idx4(1, i, j, k, params)] * p[idx1(i, j + 1, k, params)]
    + a[idx4(2, i, j, k, params)] * p[idx1(i, j, k + 1, params)]
    + b[idx4(0, i, j, k, params)]
      * (p[idx1(i + 1, j + 1, k, params)] - p[idx1(i + 1, j - 1, k, params)]
       - p[idx1(i - 1, j + 1, k, params)] + p[idx1(i - 1, j - 1, k, params)])
    + b[idx4(1, i, j, k, params)]
      * (p[idx1(i, j + 1, k + 1, params)] - p[idx1(i, j - 1, k + 1, params)]
       - p[idx1(i, j + 1, k - 1, params)] + p[idx1(i, j - 1, k - 1, params)])
    + b[idx4(2, i, j, k, params)]
      * (p[idx1(i + 1, j, k + 1, params)] - p[idx1(i - 1, j, k + 1, params)]
       - p[idx1(i + 1, j, k - 1, params)] + p[idx1(i - 1, j, k - 1, params)])
    + c[idx4(0, i, j, k, params)] * p[idx1(i - 1, j, k, params)]
    + c[idx4(1, i, j, k, params)] * p[idx1(i, j - 1, k, params)]
    + c[idx4(2, i, j, k, params)] * p[idx1(i, j, k - 1, params)]
    + wrk1[center];

  const float ss = (s0 * a[idx4(3, i, j, k, params)] - p[center]) * bnd[center];
  wrk2[center] = p[center] + params.omega * ss;
}

kernel void himeno_copy_boundary(device const float *src [[buffer(0)]],
                                 device float *dst [[buffer(1)]],
                                 constant Params &params [[buffer(2)]],
                                 uint3 gid [[thread_position_in_grid]])
{
  uint i = gid.x;
  uint j = gid.y;
  uint k = gid.z;

  if (i >= params.mrows || j >= params.mcols || k >= params.mdeps) {
    return;
  }

  if (i != 0 && i != params.imax && j != 0 && j != params.jmax && k != 0 && k != params.kmax) {
    return;
  }

  const uint center = idx1(i, j, k, params);
  dst[center] = src[center];
}
