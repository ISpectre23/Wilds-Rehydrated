local persistence=require("WildsRehydrated/persistence")
local count=0
local function test(name,fn) fn();count=count+1;print("PASS persistence: "..name) end
test("deferred writes wait for the last edit and are idle without pending data",function()
 local now,writes,reads=0,0,0
 local q=persistence.deferred(function()writes=writes+1;return true end,function()reads=reads+1;return now end)
 for _=1,100 do q.tick()end;assert(reads==0 and writes==0)
 q.mark();now=.3;q.tick();assert(writes==0)
 q.mark();now=.6;q.tick();assert(writes==0)
 now=.66;q.tick();assert(writes==1 and not q.pending());q.tick();assert(writes==1)
end)
test("explicit save and reset flush the last pending edit once",function()
 local n=0;local q=persistence.deferred(function()n=n+1;return true end,function()return 0 end)
 q.mark();assert(q.flush()and n==1 and not q.pending());q.flush();assert(n==1)
 q.flush(true);assert(n==2)
end)
test("failed deferred writes stay pending and throttle retries",function()
 local now,n,fail=0,0,true
 local q=persistence.deferred(function()n=n+1;return not fail end,function()return now end)
 q.mark();now=.4;q.tick();assert(n==1 and q.pending())
 for _=1,100 do q.tick()end;assert(n==1)
 now=1.41;fail=false;q.tick();assert(n==2 and not q.pending())
end)
test("throwing writers retain pending data and surface the exception",function()
 local q=persistence.deferred(function()error("write exploded")end,function()return 0 end)
 q.mark();local ok,err=q.flush();assert(not ok and tostring(err):find("write exploded",1,true)and q.pending())
end)
test("bad clocks and clock rollback never lose pending saves",function()
 local now,n=1,0;local q=persistence.deferred(function()n=n+1;return true end,function()return now end)
 q.mark();now=.5;q.tick();assert(n==0);now=.86;q.tick();assert(n==1)
 now=0/0;q.mark();for _=1,20 do q.tick()end;assert(n==1);q.tick();assert(n==2)
end)


test("clock recovery retains the failed-save retry interval",function()
    local now,writes=0,0
    local q=persistence.deferred(function() writes=writes+1;return false end,function() return now end)
    q.mark();now=0/0;q.flush();assert(writes==1 and q.pending())
    now=10;q.tick();now=10.4;q.tick();assert(writes==1)
    now=11.01;q.tick();assert(writes==2 and q.pending())
end)

print(count.." persistence tests passed")
