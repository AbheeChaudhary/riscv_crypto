## 12 MHz Clock (LVCMOS33)
set_property -dict { PACKAGE_PIN F14   IOSTANDARD LVCMOS33 } [get_ports { clk_12mhz_i }];
create_clock -add -name sys_clk_pin -period 83.333 -waveform {0 41.667} [get_ports { clk_12mhz_i }];

## Reset Pushbutton (BTN0) & Backup Tamper Switch (SW0)
set_property -dict { PACKAGE_PIN G15   IOSTANDARD LVCMOS33 } [get_ports { btn0_rst_i }];
set_property -dict { PACKAGE_PIN H14   IOSTANDARD LVCMOS33 } [get_ports { sw0_tamper_i }];

## RGB LED 0 (LD0: Green = Authentic, Red = Lockdown)
set_property -dict { PACKAGE_PIN J15   IOSTANDARD LVCMOS33 } [get_ports { led0_r }];
set_property -dict { PACKAGE_PIN G17   IOSTANDARD LVCMOS33 } [get_ports { led0_g }];
set_property -dict { PACKAGE_PIN F15   IOSTANDARD LVCMOS33 } [get_ports { led0_b }];

## 4 Green LEDs (LD2-LD5: Live Decrypted Temperature Bits)
set_property -dict { PACKAGE_PIN E18   IOSTANDARD LVCMOS33 } [get_ports { led_temp_o[0] }];
set_property -dict { PACKAGE_PIN F13   IOSTANDARD LVCMOS33 } [get_ports { led_temp_o[1] }];
set_property -dict { PACKAGE_PIN E13   IOSTANDARD LVCMOS33 } [get_ports { led_temp_o[2] }];
set_property -dict { PACKAGE_PIN H15   IOSTANDARD LVCMOS33 } [get_ports { led_temp_o[3] }];

## Pmod JC: CJMCU-75 I2C + Arduino D4 Open-Drain Attacker (internal 3.3V PULLUP)
set_property -dict { PACKAGE_PIN U15   IOSTANDARD LVCMOS33 PULLUP true } [get_ports { pmod_jc1_scl }];
set_property -dict { PACKAGE_PIN V16   IOSTANDARD LVCMOS33 PULLUP true } [get_ports { pmod_jc2_sda }];
set_property -dict { PACKAGE_PIN U17   IOSTANDARD LVCMOS33 PULLUP true } [get_ports { pmod_jc3_atk_n }];

## Pmod JD: 8-Channel Logic Analyzer Outputs
set_property -dict { PACKAGE_PIN V15   IOSTANDARD LVCMOS33 } [get_ports { pmod_jd1_scl }];
set_property -dict { PACKAGE_PIN U12   IOSTANDARD LVCMOS33 } [get_ports { pmod_jd2_sda }];
set_property -dict { PACKAGE_PIN V13   IOSTANDARD LVCMOS33 } [get_ports { pmod_jd3_act }];
set_property -dict { PACKAGE_PIN T12   IOSTANDARD LVCMOS33 } [get_ports { pmod_jd4_tamp }];
set_property -dict { PACKAGE_PIN T13   IOSTANDARD LVCMOS33 } [get_ports { pmod_jd7_lock }];

## Arty S7-50 Configuration Voltage & Bank 34 Reference
set_property CONFIG_VOLTAGE 3.3 [current_design]
set_property CFGBVS VCCO [current_design]
set_property INTERNAL_VREF 0.675 [get_iobanks 34]
