# How to use
1. Buka terminal WSL 
2. Ketik command 'make all' di src/c untuk clean inisialisasi program sebelumnya dan convert main.c to program.hex dan replace initial begin di axi_rom.v sesuai program main.c terbaru
3. Ketik 'make clean' di src/c atau di picorv32_learn folder untuk membersihkan ulang file-file yang tidak digunakan dalam folder
4. Ketik 'make sim' di root directory untuk mensimulasikan rtl berdasarkan testbench di folder tb
5. Ketik 'make build' di root directory untuk menjalankan synthesis vivado di board yang di pilih di viv/tcl/set_variables.tcl
6. Report Synthesis akan berada di viv/res/report/.

# Ganti board FPGA :
1. Buka viv/tcl/set_variables.tcl
2. Ganti board_name dan fpga_part sesuai dengan board FPGA yang digunakan

# Notes :
Reset boart Zynq Z-Lite --> active low
Reset boart Zynq Z-Lite --> active high