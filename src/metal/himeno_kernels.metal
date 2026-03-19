#include <metal_stdlib>
using namespace metal;

#define HIMENO_TILE_I 4u
#define HIMENO_TILE_J 4u
#define HIMENO_TILE_K 4u
#define HIMENO_TG_I (HIMENO_TILE_I + 2u)
#define HIMENO_TG_J (HIMENO_TILE_J + 2u)
#define HIMENO_TG_K (HIMENO_TILE_K + 2u)
#define HIMENO_TG_THREADS (HIMENO_TILE_I * HIMENO_TILE_J * HIMENO_TILE_K)
#define HIMENO_TG_VOLUME (HIMENO_TG_I * HIMENO_TG_J * HIMENO_TG_K)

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
  return ((k * HIMENO_TG_J) + j) * HIMENO_TG_I + i;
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
  threadgroup float p_tile[HIMENO_TG_VOLUME];

  const uint local_linear = (ltid.z * HIMENO_TILE_J + ltid.y) * HIMENO_TILE_I + ltid.x;
  const uint group_base_i = tgid.x * HIMENO_TILE_I + 1u;
  const uint group_base_j = tgid.y * HIMENO_TILE_J + 1u;
  const uint group_base_k = tgid.z * HIMENO_TILE_K + 1u;
  const uint max_i = params.mrows - 1u;
  const uint max_j = params.mcols - 1u;
  const uint max_k = params.mdeps - 1u;

  for (uint load = local_linear; load < HIMENO_TG_VOLUME; load += HIMENO_TG_THREADS) {
    const uint ti = load % HIMENO_TG_I;
    const uint tj = (load / HIMENO_TG_I) % HIMENO_TG_J;
    const uint tk = load / (HIMENO_TG_I * HIMENO_TG_J);

    const int gi = clamp((int)group_base_i + (int)ti - 1, 0, (int)max_i);
    const int gj = clamp((int)group_base_j + (int)tj - 1, 0, (int)max_j);
    const int gk = clamp((int)group_base_k + (int)tk - 1, 0, (int)max_k);

    p_tile[load] = p[idx1((uint)gi, (uint)gj, (uint)gk, params)];
  }

  threadgroup_barrier(mem_flags::mem_threadgroup);

  const uint i = group_base_i + ltid.x;
  const uint j = group_base_j + ltid.y;
  const uint k = group_base_k + ltid.z;

  if (i >= params.imax || j >= params.jmax || k >= params.kmax) {
    return;
  }

  const uint ti = ltid.x + 1u;
  const uint tj = ltid.y + 1u;
  const uint tk = ltid.z + 1u;
  const uint center = idx1(i, j, k, params);
  const uint p_center = tile_idx(ti, tj, tk);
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

  const float ss = (s0 * a[idx4(3, i, j, k, params)] - p_tile[p_center]) * bnd[center];
  wrk2[center] = p_tile[p_center] + params.omega * ss;
}
