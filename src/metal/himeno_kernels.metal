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

kernel void himeno_jacobi(device const float *coeff_pack [[buffer(0)]],
                          device const float *p [[buffer(1)]],
                          device const float *bnd [[buffer(2)]],
                          device const float *wrk1 [[buffer(3)]],
                          device float *wrk2 [[buffer(4)]],
                          constant Params &params [[buffer(5)]],
                          uint3 gid [[thread_position_in_grid]])
{
  constexpr uint coeff_stride = 10u;
  uint i = gid.x + 1;
  uint j = gid.y + 1;
  uint k = gid.z + 1;

  if (i >= params.imax || j >= params.jmax || k >= params.kmax) {
    return;
  }

  const uint center = index_3d(i, j, k, params);
  const uint coeff_base = center * coeff_stride;
  const float s0 =
      coeff_pack[coeff_base + 0u] * p[index_3d(i + 1, j, k, params)]
    + coeff_pack[coeff_base + 1u] * p[index_3d(i, j + 1, k, params)]
    + coeff_pack[coeff_base + 2u] * p[index_3d(i, j, k + 1, params)]
    + coeff_pack[coeff_base + 4u]
      * (p[index_3d(i + 1, j + 1, k, params)] - p[index_3d(i + 1, j - 1, k, params)]
       - p[index_3d(i - 1, j + 1, k, params)] + p[index_3d(i - 1, j - 1, k, params)])
    + coeff_pack[coeff_base + 5u]
      * (p[index_3d(i, j + 1, k + 1, params)] - p[index_3d(i, j - 1, k + 1, params)]
       - p[index_3d(i, j + 1, k - 1, params)] + p[index_3d(i, j - 1, k - 1, params)])
    + coeff_pack[coeff_base + 6u]
      * (p[index_3d(i + 1, j, k + 1, params)] - p[index_3d(i - 1, j, k + 1, params)]
       - p[index_3d(i + 1, j, k - 1, params)] + p[index_3d(i - 1, j, k - 1, params)])
    + coeff_pack[coeff_base + 7u] * p[index_3d(i - 1, j, k, params)]
    + coeff_pack[coeff_base + 8u] * p[index_3d(i, j - 1, k, params)]
    + coeff_pack[coeff_base + 9u] * p[index_3d(i, j, k - 1, params)]
    + wrk1[center];

  const float ss = (s0 * coeff_pack[coeff_base + 3u] - p[center]) * bnd[center];
  wrk2[center] = p[center] + params.omega * ss;
}
