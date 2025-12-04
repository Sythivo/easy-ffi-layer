--!strict

local ffi = require("./ffi");

local int = ffi.types.i32;
local uint = ffi.types.u32;
local bool = ffi.types.u8;
local float = ffi.types.float;

local Color = ffi.struct({
    { r = ffi.types.u8 },
    { g = ffi.types.u8 },
    { b = ffi.types.u8 },
    { a = ffi.types.u8 },
});

local Matrix = ffi.struct({
    { m0 = float }, { m4 = float }, { m8 = float }, { m12 = float },
    { m1 = float }, { m5 = float }, { m9 = float }, { m13 = float },
    { m2 = float }, { m6 = float }, { m10 = float }, { m14 = float },
    { m3 = float }, { m7 = float }, { m11 = float }, { m15 = float },
});

local Texture = ffi.struct({
    { id = uint },
    { width = int },
    { height = int },
    { mipmaps = int },
    { format = int },
});
local Texture2D = Texture
print(Texture)

local RenderTexture = ffi.struct({
    { id = uint },
    { texture = Texture },
    { depth = Texture },
});
print(RenderTexture)

local texture = Texture:new {
    id = 1,
    width = 1024,
    height = 1024,
    mipmaps = 1,
    format = 1
}

local render = RenderTexture:new {
    id = 1,
    texture = texture,
}

print(render.texture)
print(render.depth)

render.depth = texture
print(render.depth)

render.depth = {
    id = 2,
    width = 512,
    height = 512,
    mipmaps = 1,
    format = 1
}
print(render.depth)

print(texture.width)
print(texture())
texture.width = 200
print(texture.width)
print(texture())


local Shader = ffi.struct({
    { id = uint },
    { locs = ffi.pointer(ffi.array(int, 32)) },
});

local MaterialMap = ffi.struct({
    { texture = Texture2D },
    { color = Color },
    { value = float },
});

local Material = ffi.struct({
    { shader = Shader },
    { maps = ffi.pointer(ffi.array(MaterialMap, 12)) },
    { params = ffi.array(float, 4) },
});

local Model = ffi.struct({
    { transform = Matrix },
    { meshCount = int },
    { materialCount = int },
    { meshes = ffi.types.pointer },
    { materials = ffi.pointer(ffi.array(Material, 1)) },
    { meshMaterial = ffi.types.pointer },
    { boneCount = int },
    { bones = ffi.types.pointer },
    { bindPose = ffi.types.pointer },
});

local mats = ffi.create(ffi.array(Material, 1));

mats[0] = {
    shader = {
        locs = ffi.create(ffi.array(int, 32))
    },
    maps = ffi.create(ffi.array(MaterialMap, 12))
}

local model = Model:new{
    materials = mats
}

print(model.materials[0].maps[0].texture)
model.materials[0].maps[0].texture = texture
print(model.materials[0].maps[0].texture)

