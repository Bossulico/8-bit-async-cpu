<details>
<summary><b>CPU schematic / screenshot</b></summary>

![8-bit async CPU layout](CPU.png)

</details>


## How to Use:
1. Open `Hardware/Logic_Board.circ` in **Logisim-evolution** *(may take a moment to load)*.
2. Go to the `CPU_8` circuit.
3. Locate the **"256 Bytes ROM"** section.
4. Right-click the ROM module and select **Load Image...**
5. Browse to and select `Hardware/ROM.bin`.

## How to Compile Firmware:
Inside the `Hardware` folder, run:
.\LASM.exe ROM.asm ROM.bin

## Documentation:
- **ISA:** [`Hardware/ISA.txt`](Hardware/ISA.txt) *(use a tab size of 8 spaces for proper alignment)*
- **Modules:** [`Hardware/Modules.txt`](Hardware/Modules.txt)

## Work in Progress
- **Firmware:** Complete the firmware (currently, it only displays pressed numbers on the display).
- **CPU:** Extend memory to around 64–128 bytes and expand the memory bus to 10 bits.