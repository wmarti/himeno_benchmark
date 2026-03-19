#include <metal_stdlib>
using namespace metal;

struct Params {
  uint mimax;
  uint mjmax;
  uint mkmax;
  uint imax;
  uint jmax;
  uint kmax;
  float omega;
};

inline uint index_3d(uint i, uint j, uint k, constant Params &params)
{
  return ((i * params.mjmax) + j) * params.mkmax + k;
}

inline uint index_4d(uint n, uint i, uint j, uint k, constant Params &params)
{
  return (((n * params.mimax) + i) * params.mjmax + j) * params.mkmax + k;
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

  const uint center = index_3d(i, j, k, params);
  const float s0 =
      a[index_4d(0, i, j, k, params)] * p[index_3d(i + 1, j, k, params)]
    + a[index_4d(1, i, j, k, params)] * p[index_3d(i, j + 1, k, params)]
    + a[index_4d(2, i, j, k, params)] * p[index_3d(i, j, k + 1, params)]
    + b[index_4d(0, i, j, k, params)]
      * (p[index_3d(i + 1, j + 1, k, params)] - p[index_3d(i + 1, j - 1, k, params)]
       - p[index_3d(i - 1, j + 1, k, params)] + p[index_3d(i - 1, j - 1, k, params)])
    + b[index_4d(1, i, j, k, params)]
      * (p[index_3d(i, j + 1, k + 1, params)] - p[index_3d(i, j - 1, k + 1, params)]
       - p[index_3d(i, j + 1, k - 1, params)] + p[index_3d(i, j - 1, k - 1, params)])
    + b[index_4d(2, i, j, k, params)]
      * (p[index_3d(i + 1, j, k + 1, params)] - p[index_3d(i - 1, j, k + 1, params)]
       - p[index_3d(i + 1, j, k - 1, params)] + p[index_3d(i - 1, j, k - 1, params)])
    + c[index_4d(0, i, j, k, params)] * p[index_3d(i - 1, j, k, params)]
    + c[index_4d(1, i, j, k, params)] * p[index_3d(i, j - 1, k, params)]
    + c[index_4d(2, i, j, k, params)] * p[index_3d(i, j, k - 1, params)]
    + wrk1[center];

  const float ss = (s0 * a[index_4d(3, i, j, k, params)] - p[center]) * bnd[center];
  wrk2[center] = p[center] + params.omega * ss;
}
