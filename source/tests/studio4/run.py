# *******************************************************************************************
# *******************************************************************************************
#
#       Name :      run.py
#       Purpose :   Check the memory, the picture, the tone, the keypads, cartridges, the menu and the games.
#       Date :      26th December 2026
#       Author :    Paul Robson (paul@robsons.org.uk) and claude.ai
#
# *******************************************************************************************
# *******************************************************************************************
#
#       python3 run.py      The first part needs nothing else. It uses a small ROM of its own, below, that does what the games need :
#                           it runs a cartridge, sends the picture, counts the timers down and plays the tone. It was written from
#                           what documents/development/hardware.md says a program can use, and has nothing of RCA's.
#
#                           The second part is with RCA's, if it is in build/roms/rca-studio-iv. Those are the first emulator's checks.
#
# *******************************************************************************************
# *******************************************************************************************

import os,shutil,socket,struct,subprocess,sys,tempfile,time

HERE = os.path.dirname(os.path.abspath(__file__))
TOP = os.path.join(HERE,"../../..")
PROGRAM = os.path.join(TOP,"build/studio4")
SOFTWARE = os.path.join(TOP,"software")
ROM = "Studio IV V3 PAL.bin"
RCA = os.path.join(TOP,"build/roms/rca-studio-iv",ROM)
sys.path.insert(0,os.path.join(HERE,"../../scripts"))
CLOCK,FRAME = 3579545,7336                                                                  # Hz, and machine cycles of 8
MS = FRAME * 8000 / CLOCK
wrong = 0

def Check(name,ok,why = ""):
    global wrong
    wrong += not ok
    print("{0:<58} {1} {2}".format(name,"ok" if ok else "WRONG","" if ok else why))

# *******************************************************************************************
#
#                                   A small assembler, and the ROM
#
# *******************************************************************************************

def Assemble(origin,*parts):                                                                # Bytes ; "name:" ; ("name",) is its low byte,
    at,names = origin,{}                                                                    # and ("name",8) its high one
    for p in parts:
        if isinstance(p,str): names[p[:-1]] = at
        else: at += len(p) if isinstance(p,list) else 1
    out = bytearray()
    for p in parts:
        if isinstance(p,list): out += bytes(p)
        elif isinstance(p,tuple): out.append((names[p[0]] >> (p[1] if len(p) > 1 else 0)) & 0xFF)
    return bytes(out)

def SET(r,a):   return [ 0xF8,a >> 8,0xB0 + r,0xF8,a & 0xFF,0xA0 + r ]                      # LDI, PHI, LDI, PLO
def STORE(a,d): return SET(15,a) + [ 0xF8,d,0x5F ]
def NOTE(hz):   return round(CLOCK / 32 / hz) - 1

def OwnROM():
    notes = bytes(NOTE(523.25 * 2 ** (n / 12)) for n in (0,2,4,5,7,9,11,12,14,16,17,19,21,23,24))
    start = Assemble(0,
        SET(2,0x27BF),SET(1,0x0204),                                                        # The stack, and the interrupt
        STORE(0x27F2,0x20),STORE(0x27F4,0x30),
        SET(14,0x1000),[ 0x0E,0xFB,0xAA,0x32 ],("cartridge",),SET(14,0x0800),[ 0x0E,0xFB,0xAA,0x32 ],("cartridge",),
        SET(3,0x0100),[ 0xD3 ],                                                             # None : the pattern
        "cartridge:",[ 0x1E,0x1E,0x4E,0xB3,0x4E,0xA3,0xD3 ])                                # AA 00, an address, and 50 00 : run it
    pattern = Assemble(0x100,                                                               # What the picture's test is of
        SET(15,0x2000),"pixels:",[ 0x8F,0x5F,0x1F,0x9F,0xFB,0x24,0x3A ],("pixels",),
        SET(15,0x2800),"colours:",[ 0xE2,0x9F,0x52,0x8F,0xF4,0x5F,0x1F,0x9F,0xFB,0x2C,0x3A ],("colours",),
        STORE(0x27F4,0x72),[ 0xEF,0x64,0xE2 ],"ever:",[ 0x30 ],("ever",))
    LINE = [ 0x65,0x00,0x89,0xA0,0x99,0xB0,0xE1 ]                                           # OUT 5, and R0 back to the row : 28 cycles
    interrupt = Assemble(0x200,
        "exit:",[ 0x72,0xF6,0x72,0x70 ],
        "interrupt:",[ 0x22,0x78,0x22,0x73,0x7E,0x52 ],                                     # T, D and DF kept
        SET(10,0x27F2),[ 0x4A,0xB0,0x4A,0xA0,0xE1,0xF8,64,0xA8,0x0A,0xFA,0x40,0x32 ],("two",),
        "three:",[ 0x90,0xB9,0x80,0xA9 ],LINE,LINE,[ 0x65,0x00,0x28,0x88,0x3A ],("three",),[ 0x30 ],("timers",),
        "two:",[ 0x90,0xB9,0x80,0xA9 ],LINE,[ 0x65,0x00,0x28,0x88,0x3A ],("two",),
        "timers:",SET(10,0x27ED),[ 0x0A,0x32 ],("quiet",),[ 0x2A,0x0A,0x32 ],("quiet",),[ 0xEA,0x61,0x7B,0x30 ],("count",),
        "quiet:",[ 0x7A ],"count:",SET(10,0x27ED),
        *[ p for n in "DEF" for p in ([ 0x0A,0x32 ],("zero" + n,),[ 0xFF,1,0x5A ],"zero" + n + ":",[ 0x1A ]) ],
        [ 0xE2,0x30 ],("exit",))
    rom = bytearray(b"\xFF" * 0x800)
    for at,part in ((0,start),(0x100,pattern),(0x200,interrupt),(0x481,notes)): rom[at:at + len(part)] = part
    return bytes(rom)

def Cartridge(name,blocks,title = "",version = 1,extra = b""):                              # blocks : (address, bytes)
    header = bytearray(b"RCA4" + bytes([ version,len(blocks),0,0 ]) + title.encode().ljust(32,b"\0")).ljust(256,b"\0")
    for n,(at,data) in enumerate(blocks): header[0x80 + n * 4:0x84 + n * 4] = bytes([ at >> 8,at & 0xFF,(len(data) + 4095) // 4096,0 ])
    open(name,"wb").write(header + b"".join(d.ljust((len(d) + 4095) // 4096 * 4096,b"\xFF") for _,d in blocks) + extra)

def Program(name,*parts): Cartridge(name,[ (0x1000,bytes([ 0xAA,0,0x10,6,0x50,0 ]) + Assemble(0x1006,*parts)) ])

# *******************************************************************************************
#
#                                             Running it
#
# *******************************************************************************************

def Card(work,rom):                                                                         # A storage directory, with a ROM
    os.makedirs(os.path.join(work,"systems/roms/rca-studio-iv"))
    open(os.path.join(work,"systems/roms/rca-studio-iv",ROM),"wb").write(rom)

class Result: pass

def Run(work,ms,*options):
    dump,shot,sound = [ os.path.join(work,n) for n in ("dump","shot","sound") ]
    for f in (dump,shot,sound):
        if os.path.exists(f): os.remove(f)
    p = subprocess.run([ PROGRAM,"-storage",work,"-headless","-speed","0","-frames",str(int(ms / MS)),"-dump",dump,"-screenshot",shot,"-samples",sound,*options ],
                       stdout = subprocess.PIPE,stderr = subprocess.STDOUT)
    r = Result()
    r.log,r.code = p.stdout.decode(),p.returncode
    if p.returncode != 0: return r
    data = open(shot,"rb").read()
    r.memory,r.picture = open(dump,"rb").read(),data[data.index(b"255\n") + 4:]
    r.sound = struct.unpack("<{0}h".format(os.path.getsize(sound) // 2),open(sound,"rb").read())[::2]
    return r

def At(r,x,y): p = ((24 + y) * 3 * 1280 + 1280 + 160 + (16 + x) * 6 + 2) * 3;return tuple(r.picture[p:p + 3])   # Pixel, and scan line

def Tones(r):                                                                               # (start, end, Hz)
    found,first,last = [],None,None
    for i in [ i for i,v in enumerate(r.sound) if abs(v) > 1000 ] + [ 1 << 40 ]:
        if last is not None and i - last > 2400: found.append((first,last));first = None
        if first is None: first = i
        last = i
    def Hertz(s): ups = [ i for i in range(1,len(s)) if s[i - 1] < 0 <= s[i] ];return 48000 * (len(ups) - 1) / (ups[-1] - ups[0]) if len(ups) > 1 else 0
    return [ (a / 48000,b / 48000,Hertz(r.sound[a:b])) for a,b in found ]

def Near(value,wanted,slack): return abs(value - wanted) <= slack
def Colours(*values): return [ tuple((v >> s & 15) * 17 for s in (8,4,0)) for v in values ]
FORE = Colours(0x111,0xF44,0x44F,0xF4F,0x4F4,0xFF4,0x4FF,0xFFF)
BACK = Colours(0x000,0xA00,0x00A,0xA0A,0x0A0,0xDD0,0x0DD,0xFFF)

class Live:                                                                                 # Running, with control.py
    def __init__(self,work,*options):
        with socket.socket() as s: s.bind(("127.0.0.1",0));port = str(s.getsockname()[1])
        self.p = subprocess.Popen([ PROGRAM,"-storage",work,"-headless","-control",port,*options ],stdout = subprocess.DEVNULL,stderr = subprocess.DEVNULL)
        import control
        self.control = control
        for _ in range(50):
            try: self.link = control.Link("tcp:127.0.0.1:" + port);return
            except control.ControlError: time.sleep(0.1)
        self.p.kill();raise RuntimeError("It didn't start")
    def __enter__(self): return self
    def __exit__(self,*_): self.p.terminate();self.p.wait()
    def Peek(self,a,n = 1): return self.control.ReadMemory(self.link,a,n)
    def Key(self,*keys):
        for k in keys: self.control.PressKeys(self.link,k,0.08);time.sleep(0.08)
    def Cart(self): return [ bytes.fromhex(h).decode() for h in (self.link.Command("CART") + " ").split(" ")[:2] ]

# *******************************************************************************************
#
#                                     The first part : its own ROM
#
# *******************************************************************************************

LOOP = ("ever:",[ 0x30 ],("ever",))

def Memory(work):
    cart = os.path.join(work,"t.st4")
    def COPY(a,n): return SET(15,a) + SET(14,0x2400 + n) + [ 0x0F,0x5E ]
    code = STORE(0x0000,0x11) + STORE(0x1800,0x22) + STORE(0x3000,0x33) + STORE(0x8000,0x44) + STORE(0x2500,0x55) + STORE(0x2815,0xF6) + STORE(0x2BFF,7)
    for n,a in enumerate((0x3000,0x2805,0x2835,0x2845,0x2BCF)): code += COPY(a,n)
    Program(cart,code,*LOOP)
    r = Run(work,200,"-cart",cart);m = r.memory
    Check("What can be written",m[0] == OwnROM()[0] and m[0x1800] == m[0x3000] == m[0x8000] == 0xFF and m[0x2500] == 0x55,m[0x2500:0x2501].hex())
    Check("The colours' RAM, and its copies",m[0x2400:0x2405] == bytes([ 0xFF,6,6,0,7 ]),m[0x2400:0x2405].hex())
    data = os.path.join(work,"b.bin");open(data,"wb").write(b"hello")
    Check("-load, at an address",Run(work,100,"-load",data + "@9ABC").memory[0x9ABC:0x9AC1] == b"hello")

def Picture(work):
    for name,options in (("The picture",[]),("The same, with turbo",[ "-turbo" ])):
        r,bad = Run(work,500,*options),0
        for y in range(192):
            for x in range(128):
                a = (y // 3) * 16 + x // 8
                colour = ((a & 0xFF | 0x30) + 0x28 + (a >> 8)) & 7
                bad += At(r,x,y) != (FORE[colour] if (a & 0xFF) << (x & 7) & 0x80 else BACK[2])
        around = [ At(r,x,y) for x,y in ((-1,0),(128,191),(0,-1),(0,192),(-16,-24),(143,215)) ]
        Check(name + " : every pixel",bad == 0,"{0} are wrong".format(bad))
        Check("What is around it",around == [ BACK[2] ] * 6 and tuple(r.picture[:3]) == (0,0,0),str(around))
    cart = os.path.join(work,"t.st4")
    def CONTROL(n): return STORE(0x27F4,n) + [ 0xEF,0x64,0xE2 ]
    fill = SET(14,0x2000) + [ 0xF8,0xFF,0x5E,0x1E,0x9E,0xFB,0x24,0x3A,0x0C ]                # The pixels all on, black
    for name,n,at,want in (("Two lines a row",0x35,(5,127),FORE[0]),("and none after",0x35,(5,128),BACK[5]),("White",0x3C,(5,5),FORE[7]),("Off",0x41,(5,5),BACK[1])):
        Program(cart,fill,CONTROL(n),*LOOP)
        colour = At(Run(work,300,"-cart",cart),*at)
        Check("OUT 4 : " + name,colour == want,str(colour))

def Tone(work):
    cart = os.path.join(work,"t.st4")
    for n in (0x0F,0x7E,0xFF):
        Program(cart,STORE(0x27EC,n) + STORE(0x27ED,30),*LOOP)
        want = CLOCK / 32 / (n + 1)
        for name,options,longer in (("",[],1),(", with turbo",[ "-turbo" ],1)):
            tones = Tones(Run(work,1500,"-cart",cart,*options))
            Check("The tone for {0:02X}{1}".format(n,name),len(tones) == 1 and Near(tones[0][2],want,want * 0.005) and Near(tones[0][1] - tones[0][0],30 * MS / 1000,0.005),"{0}, not {1:.1f}Hz".format(tones,want))
    Check("-mute",Tones(Run(work,1500,"-cart",cart,"-mute")) == [])

KEYS = "x123qweasdzc4rfv",",789uiojklm.0p;/"

def Pads(cart):                                                                             # It keeps what is down at 2400 (left) and 2410
    Program(cart,[ 0xE2 ],"again:",SET(15,0x2400),[ 0xF8,0,0xAC ],"key:",[ 0x8C,0x52,0x62,0x22,0xF8,0,0x3E ],("left",),[ 0xF8,1 ],"left:",[ 0x5F ],
            [ 0x8F,0xF9,0x10,0xAF,0xF8,0,0x3F ],("right",),[ 0xF8,1 ],"right:",[ 0x5F ],[ 0x8F,0xFA,0x0F,0xAF,0x1F,0x1C,0x8C,0xFF,16,0x3A ],("key",),[ 0x30 ],("again",))

def Keypads(work):
    cart = os.path.join(work,"t.st4");Pads(cart)
    good = all(Run(work,200,"-cart",cart,"-hold","{0}{1:X}@50-900".format("LR"[pad],key)).memory[0x2400:0x2420] == bytes(int(n == pad * 16 + key) for n in range(32)) for pad in (0,1) for key in range(16))
    Check("Each key of both keypads",good)
    with Live(work,"-cart",cart) as e:
        def Seen(): return [ i for i,b in enumerate(e.Peek(0x2400,32)) if b ]
        bad = []
        for pad in (0,1):
            for key,name in enumerate(KEYS[pad]):
                e.link.Command("KEYS","0","{0:02X}".format(e.control.KEYS[name]));time.sleep(0.05)
                if Seen() != [ pad * 16 + key ]: bad.append((name,Seen()))
        e.link.Command("KEYS","0")
        Check("The keyboard's keys",bad == [],str(bad))
        e.link.Command("KEYPAD","1","8021");time.sleep(0.05);seen = Seen();e.link.Command("KEYPAD","1","0")
        Check("control.py's",seen == [ 16,21,31 ],str(seen))
        pad = bytes([ 5,1,9,5,0xA1,1,9,0x30,9,0x31,0x15,0x81,0x25,0x7F,0x75,8,0x95,2,0x81,2,5,9,0x19,1,0x29,8,0x15,0,0x25,1,0x75,1,0x95,8,0x81,2,0xC0 ])
        e.link.Command("REPORT","D","12340001",pad.hex())
        moves = []
        for report in ("810000","7F0000","008100","007F00","000000"): e.link.Command("REPORT","G","12340001",report);time.sleep(0.05);moves.append(Seen())
        Check("A gamepad's directions",moves == [ [4],[6],[2],[8],[] ],str(moves))
        buttons = set()
        for b in range(4): e.link.Command("REPORT","G","12340001","0000{0:02X}".format(1 << b));time.sleep(0.05);buttons.add(tuple(Seen()))
        Check("and its buttons",buttons == { (0,),(1,),(3,),(5,) },str(buttons))

def Cartridges(work):
    name = os.path.join(work,"t.st4")
    parts = [ (0x0800,b"\xBB" + b"a" * 4095),(0x8000,b"b" * 32768) ]
    Cartridge(name,parts,"Two blocks")
    r = Run(work,50,"-start","/t.st4")
    Check("Two blocks",r.memory[0x0800:0x1800] == parts[0][1] and r.memory[0x8000:] == parts[1][1] and r.memory[0x1800] == 0xFF and "Cartridge : Two blocks" in r.log,r.log)
    one = [ (0x1000,b"a") ]
    for what,blocks,options,why in (("in the ROM",[ (0,b"a") ],{},"outside"),("in RAM",[ (0x1800,b"a") ],{},"outside"),("past the end",[ (0xF800,b"a") ],{},"outside"),
            ("that overlap",[ (0x8000,b"a" * 8000),(0x9000,b"a") ],{},"overlap"),("too long",one,{ "extra":b"x" },"wrong length"),("of another version",one,{ "version":2 },"version"),
            ("with none",[],{},"number of blocks"),("of an empty one",[ (0x1000,b"") ],{},"block size")):
        Cartridge(name,blocks,**options)
        r = Run(work,50,"-start","/t.st4")
        Check("A cartridge {0} is refused".format(what),r.code != 0 and why in r.log,r.log)
    for what,data in (("a short file",b"RCA4"),("another file",b"RCA5" + bytes(5000))):
        open(name,"wb").write(data);r = Run(work,50,"-start","/t.st4")
        Check("and " + what,r.code != 0 and ("short" in r.log or "not a" in r.log),r.log)

def Menu(work):
    os.makedirs(os.path.join(work,"software/rca-studio-iv"),exist_ok = True)
    for f in ("alpha","beta","gamma"): Cartridge(os.path.join(work,"software/rca-studio-iv",f + ".st4"),[ (0x1000,f.encode()) ],"The " + f)
    open(os.path.join(work,"software/rca-studio-iv/bad.st4"),"wb").write(b"nothing")
    with Live(work) as e:
        def Frames(): return int(e.link.Command("STATUS").split()[2],16)
        e.Key("ctrl+f11");a = Frames();time.sleep(0.2);stopped = Frames() == a
        e.Key("ctrl+f11");time.sleep(0.2)
        Check("The machine stops while the menu is open",stopped and Frames() > a)
        e.Key("ctrl+f11","down","return","esc","ctrl+f11");time.sleep(0.1);a = Frames();time.sleep(0.2)
        Check("ESC closes the list of cartridges",Frames() > a)
        e.Key("ctrl+f11","down","return","g","return");time.sleep(0.2)
        Check("A letter finds a cartridge, which starts",e.Cart() == [ "/software/rca-studio-iv/gamma.st4","The gamma" ] and e.Peek(0x1000,5) == b"gamma",str(e.Cart()))
        e.Key("ctrl+f11","down","return","b","return");time.sleep(0.2);still = e.Cart()[1];bad = Frames();time.sleep(0.1);bad = Frames() == bad
        Check("A bad one is refused, and the list stays",still == "The gamma" and bad,still)
        e.Key("b","return");time.sleep(0.2)
        Check("The same letter goes to the next",e.Cart()[1] == "The beta",str(e.Cart()))
        e.Key("ctrl+f11","down","down","down","down","right","ctrl+f11");time.sleep(0.1)
        twice = e.link.Command("SPEED")
        Check("The menu's speed",twice == "C8",twice)
    text = open(os.path.join(work,"studio4.cfg")).read()
    Check("What was chosen is kept","cartridge /software/rca-studio-iv/beta.st4" in text,text)
    with Live(work) as e: Check("and is there the next time",e.Cart()[1] == "The beta",str(e.Cart()))
    with Live(work,"-cart",os.path.join(SOFTWARE,"testcart.st4")) as e:
        e.Key("scroll");time.sleep(0.2);a = Frames();time.sleep(0.2);b = Frames();e.Key("scroll");time.sleep(0.2)
        Check("The debugger stops it, and goes",a == b and Frames() > b,"{0} {1}".format(a,b))
        e.link.Command("RESET");e.link.Command("PAUSE");e.link.Command("SETREG","RD","1234")
        Check("Registers",e.link.Command("REGS").split()[13] == "1234")

# *******************************************************************************************
#
#                       The software, with either ROM, and the first emulator's checks
#
# *******************************************************************************************

def Key(pad,row,column): return pad * 64 + column * 16 + 1,36 + row * 24 + 3                # Beside a digit of the test cartridge's
def Bar(colour,lines = 3): return colour * 16 + 8,50 * lines

def TestCartridge(work):
    cart = os.path.join(SOFTWARE,"testcart.st4")
    r = Run(work,2000,"-cart",cart)
    Check("The test cartridge : its title","Cartridge : Test cartridge" in r.log,r.log)
    Check("The keypads, blue and red",At(r,*Key(0,0,0)) == FORE[2] and At(r,*Key(1,3,3)) == FORE[1])
    colours = [ At(r,*Bar(c)) for c in range(8) ]
    Check("The eight colours",colours == FORE,str(colours))
    r = Run(work,2500,"-cart",cart,"-hold","L5@1500-3000","-hold","LF@1000-1100")
    Check("Left 5 is green, and left F makes it red",At(r,*Key(0,1,1)) == FORE[4] and At(r,-10,-10) == BACK[1])
    tones = [ t for t in Tones(r) if t[0] > 1 ]
    Check("Left 5's note",len(tones) == 1 and Near(tones[0][2],CLOCK / 32 / (r.memory[0x486] + 1),5),str(tones))
    r = Run(work,2000,"-cart",cart,"-hold","RF@1000-1100","-hold","RE@1300-1400")
    Check("Right F, 2 lines a row, and right E, white",At(r,*Bar(2)) == BACK[0] and At(r,*Bar(2,2)) == FORE[7])
    Check("which are silent",[ t for t in Tones(r) if t[0] > 0.9 ] == [])

def StarSwarm(work):
    cart = os.path.join(SOFTWARE,"starswarm.st4")
    r = Run(work,2500,"-cart",cart)
    rows = [ FORE[c] in { At(r,x,(8 + row * 4 + y) * 3) for x in range(128) for y in range(3) } for row,c in enumerate((5,1,3,6)) ]
    Check("Star Swarm : its rows, in their colours",rows == [ True ] * 4 and "Cartridge : Star Swarm" in r.log,str(rows))
    def Score(r): return [ At(r,x,y * 3) != BACK[0] for x in range(24) for y in range(1,6) ]
    first = Score(Run(work,900,"-cart",cart,"-hold","L5@500-6000"))
    r = Run(work,3300,"-cart",cart,"-hold","L5@500-6000")
    ship = [ x for x in range(128) if At(r,x,62 * 3) == FORE[4] ]
    Check("Fire starts it : the ship",len(ship) == 7,str(ship))
    r = Run(work,6000,"-cart",cart,"-hold","L5@500-6000")
    Check("Its sounds",len([ t for t in Tones(r) if t[0] > 0.5 ]) >= 3,str(Tones(r)))
    Check("It scores",any(first) and Score(r) != first)

def PlanetPatrol(work):
    cart = os.path.join(SOFTWARE,"patrol.st4")
    r = Run(work,2500,"-cart",cart)
    hills = sum(At(r,x,y * 2) == FORE[1] for x in range(128) for y in range(56,64))
    Check("Planet Patrol : its mountains",120 <= hills <= 400 and "Cartridge : Planet Patrol" in r.log,"{0} pixels".format(hills))
    Check("Its scanner",all(At(r,x,0) == FORE[5] for x in range(32,96)))
    r = Run(work,5000,"-cart",cart,"-hold","L5@500-5000","-hold","L6@1000-3000")
    sky = sum(At(r,x,y * 2) != BACK[0] for x in range(128) for y in range(8,52))
    Check("Fire starts it : the ship, and shots",sky >= 20,"{0} pixels".format(sky))
    Check("Its sounds",len([ t for t in Tones(r) if t[0] > 0.5 ]) >= 3,str(Tones(r)))

def ScreenSaver(work):                                                                      # Only RCA's has this
    r = Run(work,2500)
    drawn = sum(At(r,x,y) != BACK[2] for y in range(0,192,3) for x in range(0,128,2))
    Check("The screen saver, on blue",At(r,-10,-10) == BACK[2] and drawn > 50,"{0} points".format(drawn))
    tones = Tones(r)
    Check("Its beep : 880Hz, a quarter of a second",len(tones) >= 1 and tones[0][0] < 0.1 and Near(tones[0][2],880,5) and Near(tones[0][1] - tones[0][0],0.25,0.03),str(tones[:1]))
    r = Run(work,3500,"-hold","R5@2000-4000")
    lit = [ y for y in range(-24,216) if any(At(r,x,y) != BACK[0] for x in range(128)) ]
    Check("A right key : black, 2 lines a row",At(r,-10,-10) == BACK[0] and lit != [] and lit[-1] - lit[0] < 130,"{0}".format(lit[:1] + lit[-1:]))
    Check("and it beeps",any(t[0] >= 2 for t in Tones(r)))

def Sources(work):                                                                          # They make the files that are here
    if shutil.which("asl") is None or shutil.which("p2bin") is None: print("(asl isn't here, so the software wasn't assembled.)");return
    for name in ("testcart","starswarm","patrol"):
        made = os.path.join(work,name + ".st4")
        code = subprocess.run([ "make","-s","-C",os.path.join(SOFTWARE,name),"BUILD=" + os.path.join(work,name),"OUT=" + made ],stdout = subprocess.DEVNULL,stderr = subprocess.DEVNULL).returncode
        Check("{0}.asm makes {0}.st4".format(name),code == 0 and open(made,"rb").read() == open(os.path.join(SOFTWARE,name + ".st4"),"rb").read())

if __name__ == "__main__":
    os.environ.update(SDL_VIDEODRIVER = "dummy",SDL_AUDIODRIVER = "dummy")
    def Do(rom,parts):
        for part in parts:
            with tempfile.TemporaryDirectory() as work: Card(work,rom);part(work)
    Do(OwnROM(),(Memory,Picture,Tone,Keypads,Cartridges,Menu,TestCartridge,StarSwarm,PlanetPatrol,Sources))
    if os.path.exists(RCA): print("\nWith RCA's ROM :\n");Do(open(RCA,"rb").read(),(ScreenSaver,TestCartridge,StarSwarm,PlanetPatrol))
    else: print("(RCA's ROM isn't in build/roms/rca-studio-iv, so its part wasn't run.)")
    print("{0} wrong".format(wrong))
    sys.exit(wrong != 0)
