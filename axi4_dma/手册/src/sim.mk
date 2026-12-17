
export assert = on
export fcov = on
export ccov = on
export udl = ../cfg/tb.f
export pl ?= UVM_LOW
export uco =
export uro =
export wave = on
export initreg = x
export xprop = off

export USER_CMP_OPTS = $(uco) -sverilog +v2k -full64 -kdb -lca +plusarg_save +vcs+lic+wait\
                       -ntb_opts uvm-1.2\
                       -debug_access+all +error+99\
                       +nospecify +notimingcheck -timescale=1ns/1ps \
                       +define+UVM_PACKER_MAX_BYTES=1500000\
                       +define+UVM_DISABLE_AUTO_ITEM_RECORDING\
                       -top harness -f $(udl)

export USER_RUN_OPTS = $(uro) +vcs+lic+wait +fsdb+force -assert nopostproc\
                       +UVM_MAX_QUIT_COUNT=99,0\
                       +uvm_set_severity=*,RNDFLD,UVM_WARNING,UVM_FATAL\
                       +UVM_TESTNAME=$(tc)\
                       +UVM_VERBOSITY=$(pl)\
                       +ntb_random_seed=$(SEED)\
                       +tc=$(tc) +seed=$(SEED)

USER_RUN_OPTS += +vcs+initreg+config+../cfg/initreg_1_cfg

ifeq ($(assert),on)
    USER_CMP_OPTS += +define+ASSERT_ON
endif

ifeq ($(fcov),on)
    USER_CMP_OPTS += +define+FCOV_ON
endif

ifeq ($(ccov),on)
    USER_CMP_OPTS += -cm line+cond+fsm+tgl+assert\
	             -cm_line contassign\
	             -cm_cond ports+tf+for+event+allops\
	             -cm_tgl portsonly\
	             -cm_glitch 0
    USER_RUN_OPTS += -cm line+cond+fsm+tgl+assert
endif

ifeq ($(xprop),on)
    USER_CMP_OPTS += -xprop=../cfg/xprop_cfg
endif

ifneq ($(initreg),)
ifeq ($(initreg), 0)
	USER_RUN_OPTS += +vcs+initreg+config+../cfg/initreg_0_cfg
else ifeq ($(initreg), 1) 
	USER_RUN_OPTS += +vcs+initreg+config+../cfg/initreg_1_cfg
else ifeq ($(initreg), x) 
	USER_RUN_OPTS += +vcs+initreg+config+../cfg/initreg_x_cfg
else ifeq ($(initreg), z) 
	USER_RUN_OPTS += +vcs+initreg+config+../cfg/initreg_z_cfg
else ifeq ($(initreg), random) 
	USER_RUN_OPTS += +vcs+initreg+config+../cfg/initreg_random_cfg
else
	USER_RUN_OPTS += +vcs+initreg+config+../cfg/initreg_random_seed_cfg
endif
endif

include ../../script/prj_sim.mk
