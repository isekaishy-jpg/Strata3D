// Material maps: one bindless table (set 1, binding 0), five entries per material set: base,
// normal, ORM, emission, paint. Each instance carries its material set's token; the range table
// (binding 1, written on the frame timeline) gives the set's first entry. Vertex stages (defining
// MAP_TABLE_STAGE) compute it from the instance and pass it on at location 20.
#extension GL_EXT_nonuniform_qualifier : require
layout(set=1,binding=0) uniform sampler2DArray materialMaps[];
layout(set=1,binding=1,std430) readonly buffer MaterialMapRanges { uint mapRanges[]; };
uint mapTableOf(uint token) { return mapRanges[token&65535u]; }
#if defined(RESOLVE_IDS)
// The visibility resolve reads each pixel's instance from the packet table (passes/resolve.glsl).
#define MAP_TABLE mapRanges[mapToken&65535u]
#elif defined(MAP_TABLE_STAGE)
uint mapTableValue;
#define MAP_TABLE mapTableValue
#else
layout(location=20) flat in uint mapTableIn;
#define MAP_TABLE mapTableIn
#endif
#define baseMap materialMaps[nonuniformEXT(MAP_TABLE)]
#define normalMap materialMaps[nonuniformEXT(MAP_TABLE+1u)]
#define ormMap materialMaps[nonuniformEXT(MAP_TABLE+2u)]
#define emissionMap materialMaps[nonuniformEXT(MAP_TABLE+3u)]
#define paintMap materialMaps[nonuniformEXT(MAP_TABLE+4u)]
