-- Wizard of Wor PTB guide qualification. Native Z80 executes each documented OUT.
-- Run in a dedicated MAME session; this deliberately takes over work/display RAM.
local source = debug.getinfo(1, 'S').source:gsub('^@', ''):gsub('\\', '/')
local dir = source:match('^(.*)/[^/]*$') or '.'
local cases = assert(loadfile(dir .. '/test-vectors.lua'))()
local machine = assert(manager.machine)
local cpu = assert(machine.devices[':maincpu'])
local ram = assert(cpu.spaces['program'])
local ports = assert(cpu.spaces['io'] or cpu.spaces['i/o'])

local entry, result, sentinel = 0xD400, 0xD7FF, 0xA5
local ranges = {{0x4000, 0x7FFF}, {0xD800, 0xD9FF}}
local current, snapshot, observed, wait_frames, total_frames = 0, {}, {}, 0, 0
local running, finished, passed = false, false, 0
local tap, frame_subscription

local function checked_port(p)
  return p == 0x0C or p == 0x19 or (p >= 0x78 and p <= 0x7E)
end
local function write_tap(address, data)
  local p = address & 0xFF
  if running and checked_port(p) then observed[#observed + 1] = {p, data & 0xFF} end
end
tap = assert(ports:install_write_tap(0, ports.address_mask or 0xFFFF, 'ptb-guide', write_tap))

local function store_rows(rows)
  for _, row in ipairs(rows) do
    for i, b in ipairs(row[2]) do ram:write_u8(row[1] + i - 1, b) end
  end
end

local function start_case(test)
  -- Initialize all display bytes and both work buffers, including guard bytes.
  -- The test code and status live outside these ranges.
  for _, range in ipairs(ranges) do
    for a = range[1], range[2] do ram:write_u8(a, sentinel) end
  end
  store_rows(test.source)
  snapshot = {}
  for _, range in ipairs(ranges) do
    for a = range[1], range[2] do snapshot[a] = ram:read_u8(a) end
  end
  for _, row in ipairs(test.expected) do
    for i, b in ipairs(row[2]) do snapshot[row[1] + i - 1] = b end
  end

  -- Native DI, LD SP,$D7F0; each pair encodes LD A,n / OUT (n),A.
  local code = {0xF3, 0x31, 0xF0, 0xD7}
  local function emit(...)
    for _, b in ipairs({...}) do code[#code + 1] = b end
  end
  for _, pair in ipairs(test.writes) do
    emit(0x3E, pair[2], 0xD3, pair[1])
  end
  -- Publish completion only after the final OUT returns. Keep watchdog alive.
  emit(0x3E, 0xA5, 0x32, result & 0xFF, result >> 8, 0xDB, 0x10, 0x18, 0xFC)
  assert(entry + #code <= 0xD7F0, 'test image overlaps stack')
  for i, b in ipairs(code) do ram:write_u8(entry + i - 1, b) end
  ram:write_u8(result, 0)
  if cpu.state['SP'] then cpu.state['SP'].value = 0xD7F0 end
  if cpu.state['HALT'] then cpu.state['HALT'].value = 0 end
  observed, wait_frames, running = {}, 0, true
  cpu.state['PC'].value = entry
end

local function verify(test)
  local ok = true
  local function fail(message)
    print('  ' .. message)
    ok = false
  end
  if #observed ~= #test.writes then
    fail(string.format('I/O count: expected %d, observed %d', #test.writes, #observed))
  end
  for i, pair in ipairs(test.writes) do
    local actual = observed[i]
    if not actual or actual[1] ~= pair[1] or actual[2] ~= pair[2] then
      fail(string.format('I/O %d: expected %02X=%02X, got %s', i, pair[1], pair[2],
        actual and string.format('%02X=%02X', actual[1], actual[2]) or 'missing'))
    end
  end
  local mismatches = 0
  for _, range in ipairs(ranges) do
    for a = range[1], range[2] do
      local actual = ram:read_u8(a)
      if actual ~= snapshot[a] then
        mismatches = mismatches + 1
        if mismatches <= 8 then fail(string.format('RAM %04X: expected %02X, got %02X', a, snapshot[a], actual)) end
      end
    end
  end
  if mismatches > 0 then fail(string.format('%d RAM mismatches', mismatches)) end
  local trace = {}
  for _, pair in ipairs(observed) do trace[#trace+1] = string.format('%02X=%02X', pair[1], pair[2]) end
  print('  OUT: ' .. table.concat(trace, ' '))
  for _, row in ipairs(test.expected) do
    local bytes = {}
    for i = 1, #row[2] do bytes[#bytes+1] = string.format('%02X', ram:read_u8(row[1]+i-1)) end
    print(string.format('  %04X: %s', row[1], table.concat(bytes, ' ')))
  end
  print(string.format('[PTB] %02d %s: %s', current, test.name, ok and 'PASS' or 'FAIL'))
  if ok then passed = passed + 1 end
end

local function finish()
  finished, running = true, false
  print(string.format('[PTB] RESULT %d/%d %s', passed, #cases, passed == #cases and 'PASS' or 'FAIL'))
  machine:exit()
end

local function frame()
  if finished then return end
  total_frames = total_frames + 1
  -- Allow the original game to initialize hardware before taking over.
  if total_frames < 120 then return end
  if running then
    wait_frames = wait_frames + 1
    if ram:read_u8(result) == 0xA5 then
      running = false
      verify(cases[current])
    elseif wait_frames >= 60 then
      print(string.format('[PTB] FAIL: test %d did not complete', current))
      finish()
      return
    else
      return
    end
  end
  current = current + 1
  if current > #cases then finish(); return end
  start_case(cases[current])
end

frame_subscription = emu.add_machine_frame_notifier(function()
  local ok, err = pcall(frame)
  if not ok and not finished then
    print('[PTB] ERROR: ' .. tostring(err))
    finish()
  end
end)
print('[PTB] native Z80 qualification: ' .. #cases .. ' documented transfers')
-- Keep MAME's tap and notifier alive for the entire dedicated session.
rawset(_G, 'PtbGuideQualification', {tap=tap, frame=frame_subscription})
