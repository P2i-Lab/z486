; p2i_dlim_pm_off.asm - P2i Lab: p2i_dlim_pm.asm with the L1 off (+z486_cache_off, in the
; json). Every direct load then misses, so one issued right behind another (cases 8, 9, 11 and 14)
; waits in z486's replay slot (data_access.sv) while the older load's slow read runs, and reaches
; EX only after it: its limit check must still be made. The cases and their reports are those of
; p2i_dlim_pm.asm.
%include "p2i_dlim_pm.asm"
