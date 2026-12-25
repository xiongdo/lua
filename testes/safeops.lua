-- tests for safe navigation operators: '?.', '?[', '?:'

local function eq(a, b, msg)
  assert(a == b, msg or ("expected " .. tostring(b) .. ", got " .. tostring(a)))
end

local function pakeq(a, b)
  eq(#a, #b, "different number of results")
  for i = 1, #a do
    eq(a[i], b[i], "result " .. i .. " differs")
  end
end

-- basic '?.', '?[', '?:' on present and missing receivers
local t = {a = {b = 42}, arr = {10, 20}, v = 5}
eq(t?.a, t.a)
eq(t?.a.b, 42)
eq(t?["missing"], nil)
eq(t?.arr[2], 20)
eq(t?.arr[1], 10)
eq(t?[ "a" ], t.a)
eq(t?.v, 5)

t = nil
eq(t?.a, nil)
eq(t?["a"], nil)
eq(t?.a.b, nil)
eq(t?.x?.y, nil)
eq(t?.x:z(), nil)

local f = false
eq(f?.a, nil)
eq(f?["a"], nil)
eq(f?:m(), nil)

-- literal receivers with parentheses
eq((nil)?.a, nil)
eq((false)?.a, nil)
local ok = pcall(function() return (true)?.a end)
eq(ok, false)
ok = pcall(function() return (1)?.a end)
eq(ok, false)

-- safe method calls
local obj = {x = 10}
function obj:add(a, b) return self.x + a + b, "second", "third" end
eq(obj:add(1, 2), 13)
eq(obj?:add(1, 2), 13)
local r1, r2, r3, r4 = obj?:add(1, 2)
eq(r1, 13); eq(r2, "second"); eq(r3, "third"); eq(r4, nil)

obj = nil
eq(obj?:add(1, 2), nil)
r1, r2, r3 = obj?:add(1, 2)
eq(r1, nil); eq(r2, nil); eq(r3, nil)

-- open last-arg / last-field positions yield a single value
local t2 = {m = function(self) return "m1", "m2", "m3" end}
local function count(...) return select("#", ...), ... end
eq(count(t2?:m()), 1)
eq(count(t2?.m), 1)

-- multireturn in multiple assignment (normal, short-circuit, extra/missing)
local function mret() return "a", "b", "c" end
local mt = {m = mret}
local singlefield = {mt?:m()}  -- last list field takes one value
eq(singlefield[1], "a"); eq(singlefield[2], nil)
pakeq({(mt?:m())}, {"a"})

local function getn(...) return select("#", ...), ... end
local function wrap() return mt?:m() end
pakeq({wrap()}, {"a", "b", "c"})
local n
n, r1, r2, r3 = getn(wrap())
eq(n, 3); eq(r1, "a"); eq(r2, "b"); eq(r3, "c")

local a, b, c, d
a, b, c, d = mt?:m()
eq(a, "a"); eq(b, "b"); eq(c, "c"); eq(d, nil)
a, b = 1, 2
a, b = mt?:m()
eq(a, "a"); eq(b, "b")

local nt = nil
a, b, c, d = nt?:m()
eq(a, nil); eq(b, nil); eq(c, nil); eq(d, nil)
a = "keep"
a = nt?:m()
eq(a, nil)

-- multiple assignment to non-local variables (globals, table fields, upvalues)
SAFEOP_A, SAFEOP_B, SAFEOP_C = mt?:m()
eq(SAFEOP_A, "a"); eq(SAFEOP_B, "b"); eq(SAFEOP_C, "c")
SAFEOP_A, SAFEOP_B, SAFEOP_C = nt?:m()
eq(SAFEOP_A, nil); eq(SAFEOP_B, nil); eq(SAFEOP_C, nil)
local dst = {}
dst.x, dst.y = mt?:m()
eq(dst.x, "a"); eq(dst.y, "b")
dst.x, dst.y = nt?.m(1)
eq(dst.x, nil); eq(dst.y, nil)
do
  local upx, upy = 0, 0
  local function setfrom(src)
    upx, upy = src?:m()
    return upx, upy
  end
  eq(setfrom(mt), "a")
  eq(setfrom(nil), nil)
end
SAFEOP_A, SAFEOP_B, SAFEOP_C = nil, nil, nil

-- safe field followed by call: 't?.f()'
local tf = {f = function(x) return x + 1, x + 2 end}
a, b = tf?.f(10)
eq(a, 11); eq(b, 12)
a, b = nt?.f(10)
eq(a, nil); eq(b, nil)
eq(nt?.f(10), nil)

-- tail returns and return lists
local function tailret(x) return x?:m() end
n, r1, r2, r3 = getn(tailret(mt))
eq(n, 3); eq(r1, "a"); eq(r2, "b"); eq(r3, "c")
n, r1, r2 = getn(tailret(nil))
eq(n, 1); eq(r1, nil); eq(r2, nil)

local function retlist(x) return "pre", x?:m() end
n, r1, r2, r3, r4 = getn(retlist(mt))
eq(n, 4); eq(r1, "pre"); eq(r2, "a"); eq(r3, "b"); eq(r4, "c")
n, r1, r2, r3 = getn(retlist(nil))
eq(n, 2); eq(r1, "pre"); eq(r2, nil); eq(r3, nil)

-- tail return with open upvalues and to-be-closed variables
local function tailupval(x)
  local u = 1
  local function getu() return u end
  return x?:m(), getu
end
n, r1, r2 = getn(tailupval(nt))
eq(n, 2); eq(r1, nil); eq(type(r2), "function")

local closed = false
local function tailtbc(x)
  local c <close> = setmetatable({}, {__close = function() closed = true end})
  return x?:m()
end
eq(tailtbc(nt), nil)
eq(closed, true)
closed = false
n = tailtbc(mt)
eq(n, "a"); eq(closed, true)

-- call statements
local calls = 0
local st = {m = function(self) calls = calls + 1 end}
st?:m()
eq(calls, 1)
nt = nil
nt?:m()
eq(calls, 1)
st.f = function() calls = calls + 1 end
st?.f()
eq(calls, 2)
nt?.f()
eq(calls, 2)

-- short-circuit skips index expressions and call arguments (side effects)
local side = 0
local function bump(v) side = side + 1; return v end
nt = nil
eq(nt?[bump("k")], nil)
eq(side, 0)
eq(nt?:m(bump(1)), nil)
eq(side, 0)
eq(nt?.a.b?.c, nil)
eq(side, 0)
local nonnilt = {a = {}}
local _ = nonnilt?.a[bump("k")]
eq(side, 1)

-- receivers that are complex expressions
local b1, b2 = true, false
eq((not b1)?.x, nil)  -- 'not b1' is false, falsy -> short-circuits
eq(pcall(function() return (not b2)?.x end), false)  -- true boolean indexed -> error
eq((b1 == b2)?.x, nil)  -- comparison false -> short-circuit
eq(pcall(function() return (b1 == b1)?.x end), false)  -- boolean true indexed -> error
eq((b1 and nil)?.x, nil)
eq((b1 and {k = 99})?.k, 99)
eq(pcall(function() return (b1 == b1)?.m() end), false)

-- conditions, logic operators, arithmetic, table constructors
eq(nt?.a or "default", "default")
eq(nt?.a and "yes", nil)
eq(mt?.m and "has", "has")
if nt?.a then error("should not enter") end
local cnt = 0
while nt?.a do error("infinite loop") end
for i = 1, 5 do
  local v = nt?.a
  eq(v, nil)
end
local tab = {nt?.x, nt?.y, 3}
eq(tab[1], nil); eq(tab[2], nil); eq(tab[3], 3)
tab = {10, 20, nt?:m()}
eq(tab[1], 10); eq(tab[2], 20); eq(tab[3], nil)

-- no stale registers across loop iterations
local out = {}
local tbl = {m = function(self, v) return "R1_" .. v, "R2_" .. v end}
for i = 1, 4 do
  local recv = (i == 1) and tbl or nil
  local x, y = recv?:m(10 and i)
  out[#out + 1] = tostring(x) .. "/" .. tostring(y)
end
eq(table.concat(out, ","), "R1_1/R2_1,nil/nil,nil/nil,nil/nil")

-- more than 20 safe suffixes in one chain (old fixed pcs[20] overflow)
local deep = {}
deep.x = deep
eq(deep?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x, deep)
nt = nil
eq(nt?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x?.x, nil)

-- upvalues and globals as safe receivers
do
  local up = {k = "upval"}
  local function fu() return up?.k, up?.missing end
  eq(fu(), "upval"); eq(select(2, fu()), nil)
  up = nil
  eq(fu(), nil)
end
SAFEOP_GLOBAL_TEST = {g = 7}
eq(SAFEOP_GLOBAL_TEST?.g, 7)
eq(SAFEOP_GLOBAL_TEST?.h, nil)
SAFEOP_GLOBAL_TEST = nil
eq(SAFEOP_GLOBAL_TEST?.g, nil)

-- metamethods (__index and method lookup via __index)
local proxy = setmetatable({}, {
  __index = function(_, k) return "meta_" .. k end
})
eq(proxy?.foo, "meta_foo")
eq(proxy?["bar"], "meta_bar")

-- lexical and syntax errors must be catchable errors, never crashes
for _, src in ipairs{
  "local a = ?",
  "local a = ?123",
  "local a = 1 ? 2 : 3",
  "local a = ??",
  "x = 1 ?. a",
  "return 1 ?: a()",
  "local a = x ?[ y",
  "local a = x?.",
  "local a = x?[]",
} do
  local f, err = load(src)
  eq(f, nil, "should fail to parse: " .. src)
  eq(type(err), "string")
end

-- '?5' is NOT a number (must not parse as numeral)
eq(load("return ?5"), nil)

-- string.dump / load roundtrip
local function dumpable(x)
  local a, b = x?:m()
  return a, b, x?.k
end
local loaded = assert(load(string.dump(dumpable)))
eq(loaded(nil), nil)
local k1, k2, k3 = loaded(mt)
eq(k1, "a"); eq(k2, "b"); eq(k3, nil)

print("safeops.lua OK")
