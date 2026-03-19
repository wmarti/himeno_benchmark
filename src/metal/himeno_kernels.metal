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

inline uint tile_idx(uint i, uint j, uint k)
{
  return ((k * 6u) + j) * 6u + i;
}

inline float himeno_jacobi_tiled_point(device const float *a,
                                       device const float *b,
                                       device const float *c,
                                       threadgroup const float *p_tile,
                                       device const float *wrk1,
                                       device const float *bnd,
                                       constant Params &params,
                                       uint i,
                                       uint j,
                                       uint k,
                                       uint ti,
                                       uint tj,
                                       uint tk)
{
  const uint center = idx1(i, j, k, params);
  const uint p_center = tile_idx(ti, tj, tk);
  const float p_center_value = p_tile[p_center];
  const float s0 =
      a[idx4(0, i, j, k, params)] * p_tile[tile_idx(ti + 1u, tj, tk)]
    + a[idx4(1, i, j, k, params)] * p_tile[tile_idx(ti, tj + 1u, tk)]
    + a[idx4(2, i, j, k, params)] * p_tile[tile_idx(ti, tj, tk + 1u)]
    + b[idx4(0, i, j, k, params)]
      * (p_tile[tile_idx(ti + 1u, tj + 1u, tk)] - p_tile[tile_idx(ti + 1u, tj - 1u, tk)]
       - p_tile[tile_idx(ti - 1u, tj + 1u, tk)] + p_tile[tile_idx(ti - 1u, tj - 1u, tk)])
    + b[idx4(1, i, j, k, params)]
      * (p_tile[tile_idx(ti, tj + 1u, tk + 1u)] - p_tile[tile_idx(ti, tj - 1u, tk + 1u)]
       - p_tile[tile_idx(ti, tj + 1u, tk - 1u)] + p_tile[tile_idx(ti, tj - 1u, tk - 1u)])
    + b[idx4(2, i, j, k, params)]
      * (p_tile[tile_idx(ti + 1u, tj, tk + 1u)] - p_tile[tile_idx(ti - 1u, tj, tk + 1u)]
       - p_tile[tile_idx(ti + 1u, tj, tk - 1u)] + p_tile[tile_idx(ti - 1u, tj, tk - 1u)])
    + c[idx4(0, i, j, k, params)] * p_tile[tile_idx(ti - 1u, tj, tk)]
    + c[idx4(1, i, j, k, params)] * p_tile[tile_idx(ti, tj - 1u, tk)]
    + c[idx4(2, i, j, k, params)] * p_tile[tile_idx(ti, tj, tk - 1u)]
    + wrk1[center];

  const float ss = (s0 * a[idx4(3, i, j, k, params)] - p_center_value) * bnd[center];
  return p_center_value + params.omega * ss;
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

kernel void himeno_jacobi_tiled(device const float *a [[buffer(0)]],
                                device const float *b [[buffer(1)]],
                                device const float *c [[buffer(2)]],
                                device const float *p [[buffer(3)]],
                                device const float *bnd [[buffer(4)]],
                                device const float *wrk1 [[buffer(5)]],
                                device float *wrk2 [[buffer(6)]],
                                constant Params &params [[buffer(7)]],
                                uint3 tgid [[threadgroup_position_in_grid]],
                                uint3 ltid [[thread_position_in_threadgroup]])
{
  constexpr uint tile_i = 4u;
  constexpr uint tile_j = 4u;
  constexpr uint tile_k = 4u;
  constexpr uint thread_k = 2u;
  constexpr uint tg_i = tile_i + 2u;
  constexpr uint tg_j = tile_j + 2u;
  constexpr uint tg_k = tile_k + 2u;
  constexpr uint tg_threads = tile_i * tile_j * thread_k;
  constexpr uint tg_volume = tg_i * tg_j * tg_k;

  threadgroup float p_tile[tg_volume];

  const uint local_linear = (ltid.z * tile_j + ltid.y) * tile_i + ltid.x;
  const uint group_base_i = tgid.x * tile_i + 1u;
  const uint group_base_j = tgid.y * tile_j + 1u;
  const uint group_base_k = tgid.z * tile_k + 1u;
  const uint max_i = params.mrows - 1u;
  const uint max_j = params.mcols - 1u;
  const uint max_k = params.mdeps - 1u;

  for (uint load = local_linear; load < tg_volume; load += tg_threads) {
    const uint ti = load % tg_i;
    const uint tj = (load / tg_i) % tg_j;
    const uint tk = load / (tg_i * tg_j);

    const int gi = clamp((int)group_base_i + (int)ti - 1, 0, (int)max_i);
    const int gj = clamp((int)group_base_j + (int)tj - 1, 0, (int)max_j);
    const int gk = clamp((int)group_base_k + (int)tk - 1, 0, (int)max_k);

    p_tile[load] = p[idx1((uint)gi, (uint)gj, (uint)gk, params)];
  }

  threadgroup_barrier(mem_flags::mem_threadgroup);

  const uint i = group_base_i + ltid.x;
  const uint j = group_base_j + ltid.y;

  if (i >= params.imax || j >= params.jmax) {
    return;
  }

  const uint ti = ltid.x + 1u;
  const uint tj = ltid.y + 1u;
  const uint tk = (ltid.z * 2u) + 1u;
  const uint k0 = group_base_k + (ltid.z * 2u);

  if (k0 < params.kmax) {
    wrk2[idx1(i, j, k0, params)] = himeno_jacobi_tiled_point(a, b, c, p_tile, wrk1, bnd, params,
                                                             i, j, k0, ti, tj, tk);
  }

  const uint k1 = k0 + 1u;
  if (k1 < params.kmax) {
    wrk2[idx1(i, j, k1, params)] = himeno_jacobi_tiled_point(a, b, c, p_tile, wrk1, bnd, params,
                                                             i, j, k1, ti, tj, tk + 1u);
  }
}
