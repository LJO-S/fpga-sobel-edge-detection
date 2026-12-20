# FPGA Sobel Edge Detector 

Using Sobel kernel on Zybo Z710 Zynq FPGA to detect edges in streamed video or images over Ethernet. Processed video is streamed back on Ethernet to Host PC. 

HDL is written in VHDL, scripts in Python/TCL, testing in VUnit + Questa. 

Based off research: file:///home/ludvig/Downloads/sensors-25-03649.pdf

# Hardware
- Digilent Zybo Z7-10 
- Ethernet Cable

# Tools
- Vivado 2023.2
- Python 3.10
    - `numpy`
    - `pyqt`

# Architecture
See docs/architecture.svg

# Build & run

# Simulate

# Background
See docs/background.md


# Notes
- Canny filter much better, Sobel wins due to less computation complexity




