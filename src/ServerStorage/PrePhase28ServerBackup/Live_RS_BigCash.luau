--!strict
-- Exact nonnegative whole dollars. Persist the canonical string and format only for display.
local BigCash = {}
local MAX_DIGITS = 120
local MAX_SMALL = 10000000
local SUFFIXES = {
    "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No",
    "Dc", "Ud", "Dd", "Td", "Qad", "Qid", "Sxd", "Spd", "Ocd", "Nod", "Vg",
}

function BigCash.valid(s: unknown): boolean
    if type(s) ~= "string" or #s < 1 or #s > MAX_DIGITS then return false end
    return s == "0" or string.match(s, "^[1-9][0-9]*$") ~= nil
end

local function check(s: string)
    assert(BigCash.valid(s), "Expected a canonical cash string of 1 to 120 digits")
end

local function small(n: number, minimum: number)
    assert(type(n) == "number" and n >= minimum and n <= MAX_SMALL and n % 1 == 0,
        "Small operand must be a whole number in range")
end

function BigCash.fromSafeInteger(n: number): string
    assert(type(n) == "number" and n >= 0 and n < 2^53 and n % 1 == 0,
        "Cannot convert a negative, fractional or unsafe legacy balance")
    if n == 0 then return "0" end
    return string.format("%.0f", n)
end

function BigCash.compare(a: string, b: string): number
    check(a)
    check(b)
    if #a ~= #b then return if #a < #b then -1 else 1 end
    if a == b then return 0 end
    return if a < b then -1 else 1
end

local function digit(s: string, i: number): number
    if i < 1 then return 0 end
    return string.byte(s, i) - 48
end

local function finish(reversed: {string}): string
    assert(#reversed <= MAX_DIGITS, "Cash overflow above 120 digits")
    return string.reverse(table.concat(reversed))
end

function BigCash.add(a: string, b: string): string
    check(a)
    check(b)
    if a == "0" then return b end
    if b == "0" then return a end
    local out: {string} = {}
    local carry = 0
    for k = 0, math.max(#a, #b) - 1 do
        local sum = digit(a, #a - k) + digit(b, #b - k) + carry
        carry = if sum >= 10 then 1 else 0
        table.insert(out, string.char(48 + sum - 10 * carry))
    end
    if carry == 1 then table.insert(out, "1") end
    return finish(out)
end

function BigCash.sub(a: string, b: string): string
    local order = BigCash.compare(a, b)
    assert(order >= 0, "Cash underflow")
    if order == 0 then return "0" end
    if b == "0" then return a end
    local out: {string} = {}
    local borrow = 0
    for k = 0, #a - 1 do
        local delta = digit(a, #a - k) - digit(b, #b - k) - borrow
        borrow = if delta < 0 then 1 else 0
        table.insert(out, string.char(48 + delta + 10 * borrow))
    end
    while out[#out] == "0" do table.remove(out) end
    return finish(out)
end

-- The largest per-digit product, including carry, is 99,999,999.
function BigCash.mulSmall(a: string, m: number): string
    check(a)
    small(m, 0)
    if a == "0" or m == 0 then return "0" end
    if m == 1 then return a end
    local out: {string} = {}
    local carry = 0
    for i = #a, 1, -1 do
        local product = digit(a, i) * m + carry
        table.insert(out, string.char(48 + product % 10))
        carry = math.floor(product / 10)
    end
    while carry > 0 do
        table.insert(out, string.char(48 + carry % 10))
        carry = math.floor(carry / 10)
    end
    return finish(out)
end

function BigCash.divSmall(a: string, divisor: number): (string, number)
    check(a)
    small(divisor, 1)
    local out: {string} = {}
    local remainder = 0
    for i = 1, #a do
        local value = remainder * 10 + digit(a, i)
        local q = math.floor(value / divisor)
        remainder = value - q * divisor
        if #out > 0 or q > 0 then table.insert(out, string.char(48 + q)) end
    end
    return if #out == 0 then "0" else table.concat(out), remainder
end

-- Truncate to two decimal places. A displayed balance never rounds up to the next unit.
function BigCash.short(a: string): string
    check(a)
    local group = math.floor((#a - 1) / 3)
    if group == 0 then return a end
    local n = #a - 3 * group
    local whole = string.sub(a, 1, n)
    local fraction = string.gsub(string.sub(a, n + 1, n + 2), "0+$", "")
    local suffix = SUFFIXES[group + 1] or ("e" .. tostring(3 * group))
    return whole .. (if fraction == "" then "" else "." .. fraction) .. suffix
end

return table.freeze(BigCash)
