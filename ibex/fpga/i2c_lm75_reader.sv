module i2c_lm75_reader (
    input  logic        clk_i,         // 12 MHz board clock
    input  logic        rst_ni,
    inout  wire         i2c_scl_io,    // Pmod JC1
    inout  wire         i2c_sda_io,    // Pmod JC2
    output logic [15:0] temp_data_o,   // Live 16-bit LM75A reading
    output logic        temp_valid_o,  // Pulses on each completed I2C read
    output logic        scl_mon_o,     // Mirrored SCL -> Pmod JD1
    output logic        sda_mon_o      // Mirrored SDA -> Pmod JD2
);

  // Open-drain I2C drivers (never drive HIGH; rely on 3.3V pull-ups)
  logic scl_oe, sda_oe;
  assign i2c_scl_io = scl_oe ? 1'b0 : 1'bz;
  assign i2c_sda_io = sda_oe ? 1'b0 : 1'bz;

  // Bus readback & logic analyzer mirrors
  logic sda_in;
  assign sda_in    = i2c_sda_io;
  assign scl_mon_o = i2c_scl_io;
  assign sda_mon_o = i2c_sda_io;

  // Quarter-bit tick for 100 kHz I2C at 12 MHz (12e6 / (4 * 100e3) = 30 cycles)
  localparam int unsigned TICK_DIV = 30;
  logic [$clog2(TICK_DIV)-1:0] tick_cnt;
  logic tick;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      tick_cnt <= '0;
      tick     <= 1'b0;
    end else if (tick_cnt == TICK_DIV - 1) begin
      tick_cnt <= '0;
      tick     <= 1'b1;
    end else begin
      tick_cnt <= tick_cnt + 1'b1;
      tick     <= 1'b0;
    end
  end

  typedef enum logic [3:0] {
    ST_WAIT,
    ST_START,
    ST_ADDR,
    ST_ADDR_ACK,
    ST_READ_MSB,
    ST_M_ACK,
    ST_READ_LSB,
    ST_M_NACK,
    ST_STOP
  } state_e;

  state_e        state;
  logic   [ 1:0] phase;
  logic   [ 2:0] bit_idx;
  logic   [15:0] wait_cnt;
  logic   [ 7:0] addr_byte;
  logic   [15:0] shift_rx;

  assign addr_byte = 8'h91;  // LM75A 7-bit addr 0x48 + Read bit (1)

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      state        <= ST_WAIT;
      phase        <= 2'd0;
      bit_idx      <= 3'd7;
      wait_cnt     <= 16'd0;
      scl_oe       <= 1'b0;
      sda_oe       <= 1'b0;
      shift_rx     <= 16'h1900;  // Default 25.0 C before first read
      temp_data_o  <= 16'h1900;
      temp_valid_o <= 1'b0;
    end else begin
      temp_valid_o <= 1'b0;

      if (tick) begin
        case (state)
          ST_WAIT: begin
            scl_oe <= 1'b0;
            sda_oe <= 1'b0;
            // Wait ~10 ms (4000 ticks @ 400 kHz) between sensor polls
            if (wait_cnt == 16'd4000) begin
              wait_cnt <= 16'd0;
              phase    <= 2'd0;
              state    <= ST_START;
            end else begin
              wait_cnt <= wait_cnt + 1'b1;
            end
          end

          ST_START: begin
            case (phase)
              2'd0: begin
                scl_oe <= 1'b0;
                sda_oe <= 1'b0;
                phase  <= 2'd1;
              end
              2'd1: begin
                scl_oe <= 1'b0;
                sda_oe <= 1'b1;
                phase  <= 2'd2;
              end
              2'd2: begin
                scl_oe  <= 1'b1;
                sda_oe  <= 1'b1;
                phase   <= 2'd0;
                bit_idx <= 3'd7;
                state   <= ST_ADDR;
              end
              default: phase <= 2'd0;
            endcase
          end

          ST_ADDR: begin
            case (phase)
              2'd0: begin
                scl_oe <= 1'b1;
                sda_oe <= ~addr_byte[bit_idx];
                phase  <= 2'd1;
              end
              2'd1: begin
                scl_oe <= 1'b0;
                phase  <= 2'd2;
              end
              2'd2: begin
                scl_oe <= 1'b0;
                phase  <= 2'd3;
              end
              2'd3: begin
                scl_oe <= 1'b1;
                phase  <= 2'd0;
                if (bit_idx == 3'd0) state <= ST_ADDR_ACK;
                else bit_idx <= bit_idx - 1'b1;
              end
            endcase
          end

          ST_ADDR_ACK: begin
            case (phase)
              2'd0: begin
                scl_oe <= 1'b1;
                sda_oe <= 1'b0;
                phase  <= 2'd1;
              end
              2'd1: begin
                scl_oe <= 1'b0;
                phase  <= 2'd2;
              end
              2'd2: begin
                scl_oe <= 1'b0;
                phase  <= 2'd3;
              end
              2'd3: begin
                scl_oe  <= 1'b1;
                phase   <= 2'd0;
                bit_idx <= 3'd7;
                state   <= ST_READ_MSB;
              end
            endcase
          end

          ST_READ_MSB: begin
            case (phase)
              2'd0: begin
                scl_oe <= 1'b1;
                sda_oe <= 1'b0;
                phase  <= 2'd1;
              end
              2'd1: begin
                scl_oe <= 1'b0;
                phase  <= 2'd2;
              end
              2'd2: begin
                scl_oe <= 1'b0;
                shift_rx[8+bit_idx] <= sda_in;
                phase <= 2'd3;
              end
              2'd3: begin
                scl_oe <= 1'b1;
                phase  <= 2'd0;
                if (bit_idx == 3'd0) state <= ST_M_ACK;
                else bit_idx <= bit_idx - 1'b1;
              end
            endcase
          end

          ST_M_ACK: begin
            case (phase)
              2'd0: begin
                scl_oe <= 1'b1;
                sda_oe <= 1'b1;
                phase  <= 2'd1;
              end
              2'd1: begin
                scl_oe <= 1'b0;
                phase  <= 2'd2;
              end
              2'd2: begin
                scl_oe <= 1'b0;
                phase  <= 2'd3;
              end
              2'd3: begin
                scl_oe  <= 1'b1;
                phase   <= 2'd0;
                bit_idx <= 3'd7;
                state   <= ST_READ_LSB;
              end
            endcase
          end

          ST_READ_LSB: begin
            case (phase)
              2'd0: begin
                scl_oe <= 1'b1;
                sda_oe <= 1'b0;
                phase  <= 2'd1;
              end
              2'd1: begin
                scl_oe <= 1'b0;
                phase  <= 2'd2;
              end
              2'd2: begin
                scl_oe <= 1'b0;
                shift_rx[bit_idx] <= sda_in;
                phase <= 2'd3;
              end
              2'd3: begin
                scl_oe <= 1'b1;
                phase  <= 2'd0;
                if (bit_idx == 3'd0) state <= ST_M_NACK;
                else bit_idx <= bit_idx - 1'b1;
              end
            endcase
          end

          ST_M_NACK: begin
            case (phase)
              2'd0: begin
                scl_oe <= 1'b1;
                sda_oe <= 1'b0;
                phase  <= 2'd1;
              end
              2'd1: begin
                scl_oe <= 1'b0;
                phase  <= 2'd2;
              end
              2'd2: begin
                scl_oe <= 1'b0;
                phase  <= 2'd3;
              end
              2'd3: begin
                scl_oe <= 1'b1;
                phase  <= 2'd0;
                state  <= ST_STOP;
              end
            endcase
          end

          ST_STOP: begin
            case (phase)
              2'd0: begin
                scl_oe <= 1'b1;
                sda_oe <= 1'b1;
                phase  <= 2'd1;
              end
              2'd1: begin
                scl_oe <= 1'b0;
                sda_oe <= 1'b1;
                phase  <= 2'd2;
              end
              2'd2: begin
                scl_oe       <= 1'b0;
                sda_oe       <= 1'b0;
                temp_data_o  <= shift_rx;
                temp_valid_o <= 1'b1;
                phase        <= 2'd0;
                state        <= ST_WAIT;
              end
              default: phase <= 2'd0;
            endcase
          end

          default: state <= ST_WAIT;
        endcase
      end
    end
  end

endmodule
