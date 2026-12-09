GHDL = ghdl
FLAGS = -fsynopsys -fexplicit
SRC = src/cpu.vhd tb/tb.vhd
TOP = tb
VCD = wave.vcd
PROG ?= programs/hello.b

all: run

compile:
	cp $(PROG) program.b
	$(GHDL) -a $(FLAGS) $(SRC)
	$(GHDL) -e $(FLAGS) $(TOP)

run: compile
	$(GHDL) -r $(FLAGS) $(TOP) --vcd=$(VCD); rm -f program.b

wave: run
	gtkwave $(VCD) &

clean:
	rm -f *.cf *.o $(TOP) $(VCD) program.b

.PHONY: all compile run wave clean