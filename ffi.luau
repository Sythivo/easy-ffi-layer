--!strict

local ffi = zune.ffi;
local mem = zune.mem;

local mod = setmetatable({}, { __index = zune.ffi });

local UNQ = newproxy(false);

type FFIType = FFIArrayType | FFIDataType | FFIPointerType | FFIStructureType | StructureType | PointerType | ArrayType;

local StructureType = {}
StructureType.__index = StructureType
StructureType.__tostring = function(self: StructureType)
    local indexes = {}
    for key, t in self[UNQ].__fields do
        indexes[key] = {
            offset = self[UNQ].__type:offset(key),
            size = (t :: any):size(),
            alignment = (t :: any):alignment()
        }
    end
    return zune.io.format(indexes)
end
local Structure = {}
Structure.__tostring = function(self: Structure)
    local indexes = {}
    for key, value in self[UNQ].__struct[UNQ].__fields do
        indexes[key] = Structure.__index(self, key)
    end
    return zune.io.format(indexes)
end
local ArrayType = {}
ArrayType.__index = StructureType
ArrayType.__tostring = function(self: ArrayType)
    local type = self.__type
    local count = self.__count
    return `{type}[{count}]`
end

local PointerType = {}
PointerType.__index = PointerType
PointerType.__tostring = function(self: PointerType)
    -- local indexes = {}
    -- for key, t in self.__fields do
    --     indexes[key] = {
    --         offset = self.__type:offset(key),
    --         size = (t :: any):size(),
    --         alignment = (t :: any):alignment()
    --     }
    -- end
    -- return zune.io.format(indexes)
    return `{self.__type}*`
end
local Pointer = {}
-- Pointer.__tostring = function(self: Pointer)
--     -- local indexes = {}
--     -- for key, value in self.__struct.__fields do
--     --     indexes[key] = Structure.__index(self, key)
--     -- end
--     -- return zune.io.format(indexes)
--     return `{self.__pointer}`
-- end

local __STRUCT_CACHE: {[buffer | FFIPointer]: Structure} = setmetatable({}, {__mode = "kv"})
local __POINTER_CACHE: {[FFIPointer]: Pointer} = setmetatable({}, {__mode = "kv"})
local __POINTER_TYPE_CACHE: {[any]: PointerType} = setmetatable({}, {__mode = "kv"})
local __ARRAY_CACHE: {[any]: ArrayType} = setmetatable({}, {__mode = "kv"})

local function wrapStruct(type: StructureType, buf: buffer | FFIPointer)
    return setmetatable({
        [UNQ] = {
            __struct = type,
            __value = buf,
        },
    }, Structure);
end

local function wrapStructCached(type: StructureType, buf: buffer | FFIPointer): Structure
    local cached = __STRUCT_CACHE[buf];
    if (cached) then
        cached[UNQ].__struct = type
        return cached;
    end
    local value = wrapStruct(type, buf);
    __STRUCT_CACHE[buf] = value;
    return value;
end

local function wrapPointer(type: PointerType, ptr: FFIPointer)
    return setmetatable({
        [UNQ] = {
            __type = type,
            __pointer = ptr,
        }
    }, Pointer);
end

local function wrapPointerCached(type: PointerType, ptr: FFIPointer): Pointer
    local cached = __POINTER_CACHE[ptr];
    if (cached) then
        cached[UNQ].__type = type
        return cached;
    end
    local value = wrapPointer(type, ptr);
    __POINTER_CACHE[ptr] = value;
    return value;
end

export type Structure = typeof(wrapStruct({} :: any, buffer.create(0))) & {[string | number]: any};
export type Pointer = typeof(wrapPointer({} :: any, ffi.null)) & {[string | number]: any};

local STRUCT_READERS = {
    [ffi.types.double] = buffer.readf64 :: any,
    [ffi.types.float] = buffer.readf32,
    [ffi.types.i8] = buffer.readi8,
    [ffi.types.u8] = buffer.readu8,
    [ffi.types.i16] = buffer.readi16,
    [ffi.types.u16] = buffer.readu16,
    [ffi.types.i32] = buffer.readi32,
    [ffi.types.u32] = buffer.readu32,
    [ffi.types.vector2_32] = mem.toVector2,
    [ffi.types.vector3_32] = mem.toVector3,
    [ffi.types.i64] = function(b: buffer, offset: number)
        return mem.slice(b, offset, 8);
    end,
    [ffi.types.pointer] = function(b: buffer, offset: number)
        return ffi.ptrFromAddress(mem.slice(b, offset, 8));
    end,
}
STRUCT_READERS[ffi.types.u64] = STRUCT_READERS[ffi.types.i64];

local STRUCT_WRITERS = {
    [ffi.types.double] = buffer.writef64 :: any,
    [ffi.types.float] = buffer.writef32,
    [ffi.types.i8] = buffer.writei8,
    [ffi.types.u8] = buffer.writeu8,
    [ffi.types.i16] = buffer.writei16,
    [ffi.types.u16] = buffer.writeu16,
    [ffi.types.i32] = buffer.writei32,
    [ffi.types.u32] = buffer.writeu32,
    [ffi.types.vector2_32] = mem.writeVector2,
    [ffi.types.vector3_32] = mem.writeVector3,
    [ffi.types.i64] = function(b: buffer, offset: number, v: buffer)
        buffer.copy(b, offset, v, 0, 8);
    end,
    [ffi.types.pointer] = function(b: buffer, offset: number, ptr: Pointer | FFIPointer?)
        local p: FFIPointer? = if (type(ptr) == "userdata") then ptr elseif (ptr) then ptr() else nil;
        if (p == nil or p == ffi.null) then
            mem.set(b, 0, offset, 8)
            return;
        end
        local addr = ffi.ptr(p);
        mem.copy(b, offset, addr, 0, 8);
        ffi.free(addr);
    end,
}
STRUCT_WRITERS[ffi.types.u64] = STRUCT_WRITERS[ffi.types.i64];

local function convertTypeFields(this: StructureType, fields: {[string | number]: FFIPointer | buffer | number | vector | Structure | Pointer}): {[string | number]: FFIPointer | buffer | number | vector}
    local self = this[UNQ];
    local copy = table.clone(fields);
    for key, value in copy :: {[string | number]: any} do
        local field_type = self.__fields[key :: any];
        if (not field_type) then
            error(`unknown field '{key}'`);
        end
        if (type(field_type) == "table") then
            local meta = getmetatable(field_type);
            if (meta == StructureType or meta == ArrayType) then
                assert(type(value) == "table")
                local value_meta = getmetatable(value);
                if (value_meta == Structure) then
                    copy[key] = value()
                else
                    copy[key] = field_type[UNQ].__type:new(convertTypeFields(field_type :: any, value))
                end
                continue;
            elseif (meta == PointerType) then
                if (type(value) == "userdata") then
                    copy[key] = value
                else
                    copy[key] = value()
                end
                continue;
            end
            error("TODO: wrapped array");
        end
    end
    return copy :: any
end

function Structure.__index(this: Structure, key: string): any
    local self = this[UNQ];
    local field_type = self.__struct[UNQ].__fields[key];
    if (not field_type) then
        error(`unknown field '{key}'`);
    end
    local offset = self.__struct:offset(key);

    if (type(field_type) == "table") then
        local meta = getmetatable(field_type);
        if (meta == StructureType or meta == ArrayType) then
            local buf = mem.slice(self.__value, offset, field_type:size());
            return wrapStructCached(field_type :: any, buf);
        elseif (meta == PointerType) then
            local ptr = ffi.ptrFromAddress(mem.slice(self.__value, offset, 8));
            return wrapPointerCached(field_type :: any, ptr)
        end
        error("unknown custom");
    end

    local reader = STRUCT_READERS[field_type];
    if (not reader) then
        error(`unknown type '{field_type}'`);
    end
    if (type(self.__value) == "userdata") then
        local buf = mem.slice(self.__value, offset, field_type:size())
        return reader(buf, offset);
    else
        return reader(self.__value, offset);
    end
end

function Structure.__newindex(this: Structure, key: string, value: any)
    local self = this[UNQ];
    local field_type = self.__struct[UNQ].__fields[key];
    if (not field_type) then
        error(`unknown field '{key}'`);
    end
    local offset = self.__struct:offset(key);

    if (type(field_type) == "table") then
        local meta = getmetatable(field_type);
        if (meta == StructureType or meta == ArrayType) then
            assert(type(value) == "table");
            local value_meta = getmetatable(value);
            if (value_meta == Structure) then
                mem.copy(self.__value, offset, value(), 0, field_type:size());
            else
                mem.copy(self.__value, offset, field_type[UNQ].__type:new(convertTypeFields(field_type :: any, value)), 0, field_type:size());
            end
            return;
        elseif (meta == PointerType) then
            local ptr = if (type(value) == "userdata") then value else value();
            if (type(self.__value) == "userdata") then
                self.__value:writeptr(offset, ptr);
            else
                STRUCT_WRITERS[ffi.types.pointer](self.__value, offset, ptr);
            end
        end
        error("unknown custom");
    end

    local writer = STRUCT_WRITERS[field_type];
    if (not writer) then
        error(`unknown type '{field_type}'`);
    end
    if (type(self.__value) == "userdata") then
        local size = field_type:size();
        local copy = mem.slice(self.__value, offset, size);
        writer(copy, 0, value);
        mem.copy(self.__value, offset, copy, 0, size);
    else
        writer(self.__value, offset, value);
    end
end

function Structure.__call(this: Structure)
    return this[UNQ].__value;
end

function createStruct(fields: {{[string]: FFIType}})
    local map: {[string]: FFIType} = {};
    local copy = table.clone(fields);
    for i, field in copy do
        local field_copy = table.clone(field);
        copy[i] = field_copy;
        for key, ffi_type in field_copy do
            if (type(ffi_type) == "table") then
                map[key] = ffi_type;
                field_copy[key] = ffi_type:ffi();
                break;
            end
            map[key] = ffi_type;
            break;
        end
    end
    return setmetatable({
        [UNQ] = {
            __type = ffi.struct(copy :: any),
            __fields = map,
        },
    }, StructureType);
end

export type StructureType = typeof(createStruct({}));

function createArray(ffi_type: FFIType, count: number)
    local fields: {[number]: FFIType} = table.create(count - 1, ffi_type) :: any
    fields[0] = ffi_type;
    return setmetatable({
        [UNQ] = {
            __type = ((if (type(ffi_type) == "userdata") then ffi_type else ffi_type:ffi()) :: FFIDataType):array(count),
            __count = count,
            __fields = fields
        },
    }, ArrayType)
end

export type ArrayType = typeof(createArray(nil :: any, 0));

local POINTER_READERS = {
    [ffi.types.double] = function(p: FFIPointer)
        return p:readf64()
    end :: any,
    [ffi.types.float] = function(p: FFIPointer)
        return p:readf32()
    end,
    [ffi.types.i8] = function(p: FFIPointer)
        return p:readi8()
    end,
    [ffi.types.u8] = function(p: FFIPointer)
        return p:readu8()
    end,
    [ffi.types.i16] = function(p: FFIPointer)
        return p:readi16()
    end,
    [ffi.types.u16] = function(p: FFIPointer)
        return p:readu16()
    end,
    [ffi.types.i32] = function(p: FFIPointer)
        return p:readi32()
    end,
    [ffi.types.u32] = function(p: FFIPointer)
        return p:readu32()
    end,
    [ffi.types.i64] = function(p: FFIPointer)
        return p:readi64()
    end,
    [ffi.types.u64] = function(p: FFIPointer)
        return p:readu64()
    end,
    [ffi.types.vector2_32] = mem.toVector2,
    [ffi.types.vector3_32] = mem.toVector3,
    [ffi.types.pointer] = function(p: FFIPointer)
        return p:readptr()
    end,
}

local POINTER_WRITERS = {
    [ffi.types.double] = function(p: FFIPointer, value: number)
        p:writef64(0, value)
    end :: any,
    [ffi.types.float] = function(p: FFIPointer, value: number)
        p:writef32(0, value)
    end,
    [ffi.types.i8] = function(p: FFIPointer, value: number)
        p:writei8(0, value)
    end,
    [ffi.types.u8] = function(p: FFIPointer, value: number)
        p:writeu8(0, value)
    end,
    [ffi.types.i16] = function(p: FFIPointer, value: number)
        p:writei16(0, value)
    end,
    [ffi.types.u16] = function(p: FFIPointer, value: number)
        p:writeu16(0, value)
    end,
    [ffi.types.i32] = function(p: FFIPointer, value: number)
        p:writei32(0, value)
    end,
    [ffi.types.u32] = function(p: FFIPointer, value: number)
        p:writeu32(0, value)
    end,
    [ffi.types.i64] = function(p: FFIPointer, value: number)
        p:writei64(0, value)
    end,
    [ffi.types.u64] = function(p: FFIPointer, value: number)
        p:writeu64(0, value)
    end,
    [ffi.types.vector2_32] = function(p: FFIPointer, value: vector)
        mem.writeVector2(p, 0, value)
    end,
    [ffi.types.vector3_32] = function(p: FFIPointer, value: vector)
        mem.writeVector3(p, 0, value)
    end,
    [ffi.types.pointer] = function(p: FFIPointer, value: FFIPointer)
        p:writeptr(0, value)
    end,
}

function Pointer.__index(this: Pointer, key: string): any
    local self = this[UNQ]
    local ptr_type = self.__type[UNQ].__type;
    if (type(ptr_type) == "table") then
        local meta = getmetatable(ptr_type);
        if (meta == StructureType or meta == ArrayType) then
            return (wrapStructCached(ptr_type :: any, self.__pointer) :: any)[key];
        elseif (meta == PointerType) then
            if (key ~= "inner") then
                error("invalid pointer indexing");
            end
            return (wrapPointerCached(ptr_type :: any, self.__pointer:readptr(0)) :: any);
        end
        error("TODO: wrapped array");
    end
    if (key ~= "inner") then
        error("invalid pointer indexing");
    end

    local reader = POINTER_READERS[ptr_type];
    if (not reader) then
        error(`unknown type '{ptr_type}'`);
    end
    return reader(self.__pointer);
end

function Pointer.__newindex(this: Pointer, key: string | number, value: any)
    local self = this[UNQ]
    local ptr_type = self.__type[UNQ].__type;
    if (type(ptr_type) == "table") then
        local meta = getmetatable(ptr_type);
        if (meta == StructureType or meta == ArrayType) then
            assert(type(value) == "table");
            (wrapStructCached(ptr_type :: any, self.__pointer) :: any)[key] = value
            return;
        elseif (meta == PointerType) then
            if (key ~= "inner") then
                error("invalid pointer indexing");
            end
            local ptr = if (type(value) == "userdata") then value else value();
            POINTER_WRITERS[ffi.types.pointer](self.__pointer, ptr);
        end
        error("TODO: wrapped array");
    end

    if (key ~= "inner") then
        error("invalid pointer indexing");
    end

    local writer = POINTER_WRITERS[ptr_type];
    if (not writer) then
        error(`unknown type '{ptr_type}'`);
    end
    writer(self.__pointer, value);
end

function Pointer.__call(self: Pointer)
    return self[UNQ].__pointer;
end

function StructureType.new(self: StructureType, fields: {[string | number]: FFIPointer | buffer | number | vector | Structure | Pointer}): any
    return wrapStructCached(self, self[UNQ].__type:new(convertTypeFields(self, fields) :: any));
end
function StructureType.offset(self: StructureType, field: string)
    return self[UNQ].__type:offset(field);
end
function StructureType.size(self: StructureType)
    return self[UNQ].__type:size();
end
function StructureType.alignment(self: StructureType)
    return self[UNQ].__type:alignment();
end
function StructureType.array(self: StructureType, size: number)
    return createArray(self, size);
end
function StructureType.ffi(self: StructureType)
    return self[UNQ].__type;
end

local function createPointer(type: FFIType)
    return setmetatable({
        [UNQ] = {
            __type = type,
        },
    }, PointerType);
end
local function createPointerCached(type: FFIType)
    local cached = __POINTER_TYPE_CACHE[type];
    if (cached) then
        return cached;
    end
    local ptr = createPointer(type);
    __POINTER_TYPE_CACHE[type] = ptr;
    return ptr;
end

export type PointerType = typeof(createPointer(nil :: any))

function PointerType.size(self: PointerType)
    return ffi.types.pointer:size()
end
function PointerType.alignment(self: PointerType)
    return ffi.types.pointer:alignment()
end
function PointerType.ffi(self: PointerType)
    return ffi.types.pointer;
end

mod.struct = createStruct;
mod.pointer = createPointerCached;
mod.array = createArray;
mod.create = function(t: FFIType): any
    return wrapPointerCached(createPointerCached(t), ffi.alloc((t :: any):size(), (t :: any):alignment()));
end;

return mod;
