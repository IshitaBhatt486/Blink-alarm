# The maths

## Time left to answer

A phone has two clocks. The wall clock can be changed by you, the network or a time zone. The other counts from the last start and never jumps. While the phone stays on,

$$\text{left}=\text{deadline}_{boot}-\text{now}_{boot}$$

so changing the clock cannot stretch or shorten the window. After a restart the second clock starts at zero, and the wall clock takes over, limited to the original length:

$$\text{left}=\min\left(\text{deadline}_{wall}-\text{now}_{wall},\ \text{deadline}_{wall}-\text{start}_{wall}\right)$$

## The next ring

- Repeats are kept as a local time and converted to UTC for each day. "7:00" stays 7:00 when the clocks change, though that day has 23 or 25 hours.
- The chosen weekdays are seven bits in one number. Day $d$ is on when $\text{days}\ \&\ 2^d\neq0$.
- Only the earliest moment is given to Android, $\min(\text{all alarms},\text{all nudges})$. After it rings, the next is calculated.
- An alarm missed by up to 30 minutes, for example during a restart, still rings. Later it is skipped.

## A better time

A nudge is useful while its answer is open. With $a$ replies in $n$ nights and an overall share $m$ across all nudges,

$$p=\frac{a+4m}{n+4}$$

is a Bayesian average: four imaginary nights with your usual behaviour stop a short streak from deciding. Above 0.85 the history suggests half an hour later, below 0.15 half an hour earlier, and never before six nights. Nights at another time don't count.
