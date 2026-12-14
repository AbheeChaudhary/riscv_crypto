module arty_s7_top (
    input logic clk_12mhz_i,  // F14 (12 MHz LVCMOS33)
    input logic btn0_rst_i,   // G15 (Active-HIGH pushbutton reset)
    input logic sw0_tamper_i, // H14 (Backup manual tamper switch)

    // Pmod JC: CJMCU-75 I2C Sensor + Arduino Open-Drain Attacker
    inout wire  pmod_jc1_scl,   // U15
    inout wire  pmod_jc2_sda,   // V16
    input logic pmod_jc3_atk_n, // U17 (Active-LOW from Arduino D4, internal PULLUP)

    // Pmod JD: 8-Channel Logic Analyzer Debug Header
    output logic pmod_jd1_scl,   // CH1 (D0): Mirrored SCL
    output logic pmod_jd2_sda,   // CH2 (D1): Mirrored SDA
    output logic pmod_jd3_act,   // CH3 (D2): Active LDSENS/VRFSENS heartbeat (stops on lockdown)
    output logic pmod_jd4_tamp,  // CH4 (D3): Latched MAC mismatch / tamper alert
    output logic pmod_jd7_lock,  // CH5 (D4): Hardware core lockdown (shutdown_o)

    // Onboard LEDs
    output logic       led0_r,     // RED = Lockdown active
    output logic       led0_g,     // GREEN = Normal authenticated operation
    output logic       led0_b,
    output logic [3:0] led_temp_o  // LD2-LD5: Live decrypted temperature bits [11:8]
);

  import ibex_pkg::*;

  // --------------------------------------------------------------------------
  // 1. Reset Synchronizer & Tamper Input Synchronizer
  // --------------------------------------------------------------------------
  logic [2:0] rst_sync_q;
  logic       rst_ni;

  always_ff @(posedge clk_12mhz_i or posedge btn0_rst_i) begin
    if (btn0_rst_i) rst_sync_q <= 3'b000;
    else rst_sync_q <= {rst_sync_q[1:0], 1'b1};
  end
  assign rst_ni = rst_sync_q[2];

  // Synchronize Arduino active-LOW open-drain attack line + SW0 backup
  logic [1:0] atk_sync_q;
  logic       tamper_active;

  always_ff @(posedge clk_12mhz_i or negedge rst_ni) begin
    if (!rst_ni) atk_sync_q <= 2'b11;
    else atk_sync_q <= {atk_sync_q[0], pmod_jc3_atk_n};
  end
  assign tamper_active = (~atk_sync_q[1]) | sw0_tamper_i;

  // --------------------------------------------------------------------------
  // 2. Physical CJMCU-75 (LM75A) I2C Sensor Reader
  // --------------------------------------------------------------------------
  logic [15:0] live_temp_data;
  logic        live_temp_valid;

  i2c_lm75_reader u_lm75 (
      .clk_i       (clk_12mhz_i),
      .rst_ni      (rst_ni),
      .i2c_scl_io  (pmod_jc1_scl),
      .i2c_sda_io  (pmod_jc2_sda),
      .temp_data_o (live_temp_data),
      .temp_valid_o(live_temp_valid),
      .scl_mon_o   (pmod_jd1_scl),
      .sda_mon_o   (pmod_jd2_sda)
  );

  // --------------------------------------------------------------------------
  // 3. Instruction ROM (Pre-assembled LDSENS -> SW -> LW -> VRFSENS -> SW -> JAL)
  //    Ibex boots at boot_addr_i + 0x80; addr[4:2] maps 0x80 directly to index 0.
  // --------------------------------------------------------------------------
  logic instr_req, instr_rvalid;
  logic [31:0] instr_addr, instr_rdata;

  always_ff @(posedge clk_12mhz_i or negedge rst_ni) begin
    if (!rst_ni) begin
      instr_rvalid <= 1'b0;
      instr_rdata  <= 32'h0000_0013;  // NOP
    end else begin
      instr_rvalid <= instr_req;
      if (instr_req) begin
        case (instr_addr[4:2])
          3'd0: instr_rdata <= 32'h0000_008B;  // 0x80: LDSENS  x1        (atomic encrypt + MAC)
          3'd1:
          instr_rdata <= 32'h0010_2023;  // 0x84: SW      x1, 0(x0) (write ciphertext to bus/RAM)
          3'd2:
          instr_rdata <= 32'h0000_2103;  // 0x88: LW      x2, 0(x0) (read ciphertext from bus/RAM)
          3'd3: instr_rdata <= 32'h0001_118B;  // 0x8C: VRFSENS x3, x2    (verify MAC & decrypt)
          3'd4:
          instr_rdata <= 32'h0030_2223;  // 0x90: SW      x3, 4(x0) (write plaintext temp to LEDs)
          3'd5: instr_rdata <= 32'hFEDF_F06F;  // 0x94: JAL     x0, -20   (loop back to 0x80)
          default: instr_rdata <= 32'h0000_0013;
        endcase
      end
    end
  end

  // --------------------------------------------------------------------------
  // 4. Shared Data RAM + Physical Bus-Tamper Fault Injection Point
  // --------------------------------------------------------------------------
  logic data_req, data_rvalid, data_we;
  logic [3:0] data_be;
  logic [31:0] data_addr, data_wdata, data_rdata;
  logic [31:0] ram_cipher_slot;
  logic [31:0] ram_plain_temp;

  always_ff @(posedge clk_12mhz_i or negedge rst_ni) begin
    if (!rst_ni) begin
      data_rvalid     <= 1'b0;
      data_rdata      <= 32'h0;
      ram_cipher_slot <= 32'h0;
      ram_plain_temp  <= 32'h0;
    end else begin
      data_rvalid <= data_req;
      if (data_req) begin
        if (data_we) begin
          if (data_addr[2] == 1'b0) ram_cipher_slot <= data_wdata;
          else ram_plain_temp <= data_wdata;
        end else begin
          // Physical tamper attack flips bit 0 of the ciphertext token on the shared bus
          if (data_addr[2] == 1'b0)
            data_rdata <= tamper_active ? (ram_cipher_slot ^ 32'h0000_0001) : ram_cipher_slot;
          else data_rdata <= ram_plain_temp;
        end
      end
    end
  end

  // --------------------------------------------------------------------------
  // 5. Modified Ibex RISC-V Core Instantiation
  // --------------------------------------------------------------------------
  logic crypto_tamper, crypto_shutdown;

  ibex_top #(
      .PMPEnable (1'b0),
      .RV32E     (1'b0),
      .RV32M     (RV32MNone),
      .RV32B     (RV32BNone),
      .RegFile   (RegFileFPGA),
      .ICache    (1'b0),
      .SecureIbex(1'b0)
  ) u_ibex_top (
      .clk_i                    (clk_12mhz_i),
      .rst_ni                   (rst_ni),
      .test_en_i                (1'b0),
      .ram_cfg_icache_tag_i     ('0),
      .ram_cfg_rsp_icache_tag_o (),
      .ram_cfg_icache_data_i    ('0),
      .ram_cfg_rsp_icache_data_o(),
      .hart_id_i                (32'h0),
      .boot_addr_i              (32'h0000_0000),

      .instr_req_o       (instr_req),
      .instr_gnt_i       (instr_req),
      .instr_rvalid_i    (instr_rvalid),
      .instr_addr_o      (instr_addr),
      .instr_rdata_i     (instr_rdata),
      .instr_rdata_intg_i(7'b0),
      .instr_err_i       (1'b0),

      .data_req_o       (data_req),
      .data_gnt_i       (data_req),
      .data_rvalid_i    (data_rvalid),
      .data_we_o        (data_we),
      .data_be_o        (data_be),
      .data_addr_o      (data_addr),
      .data_wdata_o     (data_wdata),
      .data_wdata_intg_o(),
      .data_rdata_i     (data_rdata),
      .data_rdata_intg_i(7'b0),
      .data_err_i       (1'b0),

      .irq_software_i(1'b0),
      .irq_timer_i   (1'b0),
      .irq_external_i(1'b0),
      .irq_fast_i    (15'b0),
      .irq_nm_i      (1'b0),

      .scramble_key_valid_i(1'b0),
      .scramble_key_i      ('0),
      .scramble_nonce_i    ('0),
      .scramble_req_o      (),

      .debug_req_i        (1'b0),
      .crash_dump_o       (),
      .double_fault_seen_o(),

      .fetch_enable_i        (IbexMuBiOn),
      .alert_minor_o         (),
      .alert_major_internal_o(),
      .alert_major_bus_o     (),
      .core_sleep_o          (),
      .scan_rst_ni           (1'b1),

      .lockstep_cmp_en_o       (),
      .data_req_shadow_o       (),
      .data_we_shadow_o        (),
      .data_be_shadow_o        (),
      .data_addr_shadow_o      (),
      .data_wdata_shadow_o     (),
      .data_wdata_intg_shadow_o(),
      .instr_req_shadow_o      (),
      .instr_addr_shadow_o     (),

      // Custom off-bus sensor ingress & security outputs
      .direct_sensor_data_i({16'h0000, live_temp_data}),
      .crypto_tamper_o     (crypto_tamper),
      .crypto_shutdown_o   (crypto_shutdown)
  );

  // --------------------------------------------------------------------------
  // 6. Evaluator Observability (RGB LED + Stretched Logic Analyzer Signals)
  // --------------------------------------------------------------------------
  logic       tamper_latched_q;
  logic [9:0] lds_div_cnt;
  logic       lds_heartbeat_q;

  always_ff @(posedge clk_12mhz_i or negedge rst_ni) begin
    if (!rst_ni) begin
      tamper_latched_q <= 1'b0;
      lds_div_cnt      <= '0;
      lds_heartbeat_q  <= 1'b0;
    end else begin
      if (crypto_tamper) tamper_latched_q <= 1'b1;

      // Toggle CH3 every 1024 LDSENS fetches (~1 kHz square wave that flatlines on lockdown)
      if (instr_rvalid && (instr_rdata == 32'h0000_008B) && !crypto_shutdown) begin
        lds_div_cnt <= lds_div_cnt + 1'b1;
        if (lds_div_cnt == 10'd1023) lds_heartbeat_q <= ~lds_heartbeat_q;
      end
    end
  end

  assign pmod_jd3_act  = lds_heartbeat_q;
  assign pmod_jd4_tamp = tamper_latched_q;
  assign pmod_jd7_lock = crypto_shutdown;

  // RGB LD0: Solid GREEN during authenticated execution, Solid RED on lockdown
  assign led0_r        = crypto_shutdown;
  assign led0_g        = ~crypto_shutdown;
  assign led0_b        = 1'b0;

  // Green LEDs LD2-LD5: live decrypted integer temperature bits [11:8] (cleared on lockdown)
  assign led_temp_o    = crypto_shutdown ? 4'b0000 : ram_plain_temp[11:8];

endmodule
