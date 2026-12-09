# brainfuck-cpu

## Usage

```sh
# Run the default program
make

# Run a specific program
make PROG=programs/az.b
make PROG=programs/fib.b

# Run the default program and open its waveform in GTKWave
make wave

# Remove generated build
make clean
```