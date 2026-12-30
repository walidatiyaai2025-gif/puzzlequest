#!/usr/bin/env python3
"""PuzzleQuest economy simulation (expected-value, deterministic).

Release-prep tuning (docs/34) is the default scenario:
- repeat completion: first 5 repeats/UTC day pay 50, later repeats 10;
  rewarded-ad doubling mirrors only the first 2 repeats/day
  (first completions remain 500 and doublable).
- variety coin payouts halved: combo EV ~6 + golden EV ~9.5 +
  mystery EV 14.67 ~= 30 coins/attempt (was ~60).
- wheel extra spins capped at 1/day (was 3).
- cosmetic sinks 2,000 / 3,500 / 5,000 / 8,000 are one-time spends,
  reported separately below, not in the recurring sink assumption.

Archetype assumptions are explicit; this is expected value, not
Monte-Carlo and not real player data. Re-run after any knob change.
"""
WHEEL = {1:[(20,30),(50,25),(0,15),(100,12),(30,8),(150,5),(0,3),(300,2)],
3:[(30,30),(75,25),(0,15),(150,12),(50,8),(200,5),(0,3),(500,2)],
7:[(50,30),(100,25),(0,15),(200,12),(75,8),(300,5),(0,3),(750,2)],
14:[(75,30),(150,25),(0,15),(300,12),(100,8),(500,5),(0,3),(1000,2)]}
def wheel_ev(t): return sum(c*w for c,w in WHEEL[t])/100
def tier(streak): return 14 if streak>=14 else 7 if streak>=7 else 3 if streak>=3 else 1
MYSTERY_EV=(10+20+8+30+15+5)/6  # 14.67 coins/attempt, halved table
VARIETY_EV=6+9.5+MYSTERY_EV      # combo + golden + mystery, halved
ARCH={
 "casual": dict(days=12, att=1.5, firsts=3, dbl=0.15, extra=0.2, dc_p=0.3, dc_coins=150,
                missions=0.35, daily_p=0.8, variety_p=0.7, sink_day=60),
 "regular":dict(days=24, att=3, firsts=5, dbl=0.35, extra=0.8, dc_p=0.7, dc_coins=220,
                missions=0.65, daily_p=0.95, variety_p=0.9, sink_day=140),
 "grinder":dict(days=30, att=8, firsts=5, dbl=0.6, extra=1.0, dc_p=0.95, dc_coins=320,
                missions=0.95, daily_p=1.0, variety_p=1.0, sink_day=250),
}
def repeat_income(a):
    """Decayed repeat income incl. capped ad doubling, per active day."""
    repeats_per_day=max(0.0, a["att"]-a["firsts"]/a["days"])
    full=min(repeats_per_day,5); decayed=max(0.0,repeats_per_day-5)
    base=full*50+decayed*10
    doubled=min(repeats_per_day,2)*50*a["dbl"]
    return a["days"]*(base+doubled)
def sim(a):
    src={}; attempts=a["days"]*a["att"]
    src["start"]=300
    src["first"]=a["firsts"]*500*(1+a["dbl"])
    src["repeat"]=repeat_income(a)
    w=0
    for d in range(1,a["days"]+1):
        streak=d if a["days"]>=24 else min(d,2)
        w+=wheel_ev(tier(streak))*(1+min(a["extra"],1.0))
    src["wheel"]=w
    src["daily_reward"]=a["days"]*a["daily_p"]*(1000/7)
    src["missions"]=a["days"]*a["missions"]*(350*0.6+900/7)
    src["daily_challenge"]=a["days"]*a["dc_p"]*a["dc_coins"]
    src["variety"]=attempts*a["variety_p"]*VARIETY_EV
    src["piggy"]=0.10*(a["firsts"]*500+src["repeat"]/(1+a["dbl"]))
    total=sum(src.values()); sinks=a["days"]*a["sink_day"]
    return src,total,sinks,total-sinks
if __name__=="__main__":
    print("wheel EV coins/spin:",{t:round(wheel_ev(t),2) for t in WHEEL})
    print("mystery EV",round(MYSTERY_EV,2),"variety EV/attempt",round(VARIETY_EV,2))
    for name,a in ARCH.items():
        src,tot,sink,bal=sim(a)
        print(f"\n{name}: total_in={tot:.0f} sinks_assumed={sink:.0f} balance30d={bal:.0f}")
        print(" ",{k:round(v) for k,v in src.items()})
    print("\ncosmetic sinks (one-time): 2000 + 3500 + 5000 + 8000 = 18500")
    print("repeat farm ceiling: 5x50 + decayed 10s; ad double only first 2 repeats/day")
