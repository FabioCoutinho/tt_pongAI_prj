/*
 * Pong vs pre-trained quantized 8-bit MLP AI with VGA output.
 * Rings preset geometry remains as the game background.
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

module tt_um_fc_pong_ai (
    input  wire [7:0] ui_in,
    output wire [7:0] uo_out,
    input  wire [7:0] uio_in,
    output wire [7:0] uio_out,
    output wire [7:0] uio_oe,
    input  wire       ena,
    input  wire       clk,
    input  wire       rst_n
);

  // Control inputs, matching the workshop control map.
  wire human_up = ui_in[0];
  wire human_down = ui_in[1];
  wire ai_enable = ui_in[2];
  wire start = ui_in[3];
  wire pause = ui_in[4];
  wire reset_game = ui_in[5];
  wire serve = ui_in[6];
  wire adaptive = ui_in[7];

  localparam PADDLE_W = 8;
  localparam PADDLE_H = 64;
  localparam PADDLE_LEFT_X = 24;
  localparam PADDLE_RIGHT_X = 608;
  localparam BALL_SIZE = 8;

  wire hsync, vsync, display_on;
  wire [9:0] hpos, vpos;
  hvsync_generator hvsync_gen (
      .clk(clk),
      .reset(~rst_n),
      .hsync(hsync),
      .vsync(vsync),
      .display_on(display_on),
      .hpos(hpos),
      .vpos(vpos)
  );

  wire frame_tick = (hpos == 10'd0) && (vpos == 10'd0);

  reg running;
  reg is_paused;
  reg serve_ready;
  reg serve_to_right;
  reg [9:0] human_y;
  reg [9:0] ai_y;
  reg [9:0] ball_x;
  reg [9:0] ball_y;
  reg ball_dir_x;
  reg ball_dir_y;
  reg [1:0] ball_speed_x;
  reg [1:0] ball_speed_y;
  reg [3:0] human_score;
  reg [3:0] ai_score;
  reg [9:0] ring_frame;

  // Quantized MLP: 2 inputs -> 4 hidden ReLU neurons -> 1 signed output.
  // This is inference only. Weights are fixed software-trained INT8 constants.
  reg [3:0] ai_state;
  reg [1:0] ai_hidx;
  reg signed [15:0] ai_acc;
  reg signed [7:0] ai_x0;
  reg signed [7:0] ai_x1;
  reg signed [7:0] ai_h0;
  reg signed [7:0] ai_h1;
  reg signed [7:0] ai_h2;
  reg signed [7:0] ai_h3;
  reg signed [7:0] ai_move;

  function signed [7:0] ball_y_relative;
    input [9:0] y;
    reg [9:0] d;
    reg signed [7:0] half_d;
    begin
      if (y >= 10'd240) begin
        d = y - 10'd240;
        half_d = $signed({1'b0, d[7:1]});
        ball_y_relative = half_d;
      end else begin
        d = 10'd240 - y;
        half_d = $signed({1'b0, d[7:1]});
        ball_y_relative = -half_d;
      end
    end
  endfunction

  function signed [7:0] h1_weight;
    input [1:0] neuron;
    input [1:0] input_index;
    begin
      case ({neuron, input_index})
        4'b0000: h1_weight = -8'd52;
        4'b0001: h1_weight = 8'd4;
        4'b0100: h1_weight = -8'd39;
        4'b0101: h1_weight = 8'd32;
        4'b1000: h1_weight = -8'd127;
        4'b1001: h1_weight = -8'd49;
        4'b1100: h1_weight = 8'd83;
        4'b1101: h1_weight = -8'd35;
        default: h1_weight = 8'd0;
      endcase
    end
  endfunction

  function signed [7:0] h1_bias;
    input [1:0] neuron;
    begin
      case (neuron)
        2'd0: h1_bias = 8'd37;
        2'd1: h1_bias = -8'd55;
        2'd2: h1_bias = 8'd127;
        2'd3: h1_bias = 8'd47;
      endcase
    end
  endfunction

  function signed [7:0] h2_weight;
    input [1:0] neuron;
    begin
      case (neuron)
        2'd0: h2_weight = -8'd51;
        2'd1: h2_weight = 8'd38;
        2'd2: h2_weight = -8'd127;
        2'd3: h2_weight = 8'd28;
      endcase
    end
  endfunction

  function signed [15:0] mul_small;
    input signed [7:0] x;
    input signed [7:0] w;
    reg signed [15:0] sx;
    begin
      sx = {{8{x[7]}}, x};
      case (w)
        8'sd0: mul_small = 16'sd0;
        8'sd4: mul_small = sx <<< 2;
        8'sd32: mul_small = sx <<< 5;
        8'sd83: mul_small = (sx <<< 6) + (sx <<< 4) + (sx <<< 1) + sx;
        -8'sd52: mul_small = -((sx <<< 5) + (sx <<< 4) + (sx <<< 2));
        -8'sd39: mul_small = -((sx <<< 5) + (sx <<< 2) + (sx <<< 1) + sx);
        -8'sd127: mul_small = -((sx <<< 7) - sx);
        -8'sd49: mul_small = -((sx <<< 5) + (sx <<< 4) + sx);
        -8'sd35: mul_small = -((sx <<< 5) + (sx <<< 1) + sx);
        -8'sd51: mul_small = -((sx <<< 5) + (sx <<< 4) + (sx <<< 1) + sx);
        8'sd38: mul_small = (sx <<< 5) + (sx <<< 2) + (sx <<< 1);
        8'sd28: mul_small = (sx <<< 4) + (sx <<< 3) + (sx <<< 2);
        default: mul_small = 16'sd0;
      endcase
    end
  endfunction

  wire signed [7:0] ai_bias_cur = h1_bias(ai_hidx);
  wire [9:0] ball_speed_x_10 = {8'd0, ball_speed_x};
  wire [9:0] ball_speed_y_10 = {8'd0, ball_speed_y};
  wire [9:0] human_score_w = {3'b000, human_score, 3'b000};
  wire [9:0] ai_score_w = {3'b000, ai_score, 3'b000};

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ai_state <= 4'd0;
      ai_hidx <= 2'd0;
      ai_acc <= 16'd0;
      ai_x0 <= 8'd0;
      ai_x1 <= 8'd0;
      ai_h0 <= 8'd0;
      ai_h1 <= 8'd0;
      ai_h2 <= 8'd0;
      ai_h3 <= 8'd0;
      ai_move <= 8'd0;
    end else begin
      case (ai_state)
        4'd0: begin
          ai_hidx <= 2'd0;
          if (frame_tick && ai_enable && running && !is_paused) begin
            ai_x0 <= ball_y_relative(ball_y);
            ai_x1 <= ball_dir_y ? 8'd2 : -8'd2;
            ai_state <= 4'd1;
          end
        end

        4'd1: begin
          ai_acc <= {{8{ai_bias_cur[7]}}, ai_bias_cur};
          ai_state <= 4'd2;
        end

        4'd2: begin
          ai_acc <= ai_acc + mul_small(ai_x0, h1_weight(ai_hidx, 2'd0));
          ai_state <= 4'd3;
        end

        4'd3: begin
          ai_acc <= ai_acc + mul_small(ai_x1, h1_weight(ai_hidx, 2'd1));
          ai_state <= 4'd4;
        end

        4'd4: begin
          if (ai_acc[15]) begin
            case (ai_hidx)
              2'd0: ai_h0 <= 8'd0;
              2'd1: ai_h1 <= 8'd0;
              2'd2: ai_h2 <= 8'd0;
              2'd3: ai_h3 <= 8'd0;
            endcase
          end else if (ai_acc > 16'sd127) begin
            case (ai_hidx)
              2'd0: ai_h0 <= 8'd127;
              2'd1: ai_h1 <= 8'd127;
              2'd2: ai_h2 <= 8'd127;
              2'd3: ai_h3 <= 8'd127;
            endcase
          end else begin
            case (ai_hidx)
              2'd0: ai_h0 <= ai_acc[7:0];
              2'd1: ai_h1 <= ai_acc[7:0];
              2'd2: ai_h2 <= ai_acc[7:0];
              2'd3: ai_h3 <= ai_acc[7:0];
            endcase
          end

          if (ai_hidx == 2'd3) begin
            ai_state <= 4'd5;
          end else begin
            ai_hidx <= ai_hidx + 2'd1;
            ai_state <= 4'd1;
          end
        end

        4'd5: begin
          ai_acc <= 16'd0;
          ai_hidx <= 2'd0;
          ai_state <= 4'd6;
        end

        4'd6: begin
          ai_acc <= ai_acc + mul_small(ai_h0, h2_weight(2'd0));
          ai_state <= 4'd7;
        end

        4'd7: begin
          ai_acc <= ai_acc + mul_small(ai_h1, h2_weight(2'd1));
          ai_state <= 4'd8;
        end

        4'd8: begin
          ai_acc <= ai_acc + mul_small(ai_h2, h2_weight(2'd2));
          ai_state <= 4'd9;
        end

        4'd9: begin
          ai_acc <= ai_acc + mul_small(ai_h3, h2_weight(2'd3));
          ai_state <= 4'd10;
        end

        4'd10: begin
          if (ai_acc > 16'sd127) begin
            ai_move <= 8'd127;
          end else if (ai_acc < -16'sd128) begin
            ai_move <= -8'd128;
          end else begin
            ai_move <= ai_acc[7:0];
          end
          ai_state <= 4'd0;
        end

        default: ai_state <= 4'd0;
      endcase
    end
  end

  wire hit_left_x = (ball_x <= 10'd32) && (ball_x + BALL_SIZE >= PADDLE_LEFT_X);
  wire hit_right_x = (ball_x + BALL_SIZE >= PADDLE_RIGHT_X) && (ball_x <= PADDLE_RIGHT_X + PADDLE_W);
  wire hit_human_y = (ball_y + BALL_SIZE >= human_y) && (ball_y <= human_y + PADDLE_H);
  wire hit_ai_y = (ball_y + BALL_SIZE >= ai_y) && (ball_y <= ai_y + PADDLE_H);

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      running <= 1'b0;
      is_paused <= 1'b0;
      serve_ready <= 1'b1;
      serve_to_right <= 1'b1;
      human_y <= 10'd208;
      ai_y <= 10'd208;
      ball_x <= 10'd316;
      ball_y <= 10'd236;
      ball_dir_x <= 1'b1;
      ball_dir_y <= 1'b0;
      ball_speed_x <= 2'd1;
      ball_speed_y <= 2'd1;
      human_score <= 4'd0;
      ai_score <= 4'd0;
      ring_frame <= 10'd0;
    end else begin
      if (reset_game) begin
        running <= 1'b0;
        is_paused <= 1'b0;
        serve_ready <= 1'b1;
        serve_to_right <= 1'b1;
        human_y <= 10'd208;
        ai_y <= 10'd208;
        ball_x <= 10'd316;
        ball_y <= 10'd236;
        ball_dir_x <= 1'b1;
        ball_dir_y <= 1'b0;
        ball_speed_x <= 2'd1;
        ball_speed_y <= 2'd1;
        human_score <= 4'd0;
        ai_score <= 4'd0;
        ring_frame <= 10'd0;
      end else begin
        is_paused <= pause;
        if (start) running <= 1'b1;

        if (frame_tick) begin
          ring_frame <= ring_frame + 10'd1;

          if (human_up && human_y > 10'd3) human_y <= human_y - 10'd3;
          else if (human_down && human_y < 10'd413) human_y <= human_y + 10'd3;

          if (ai_enable && running && !is_paused) begin
            if (ai_move > 8'sd12 && ai_y < 10'd416) ai_y <= ai_y + 10'd3;
            else if (ai_move < -8'sd12 && ai_y > 10'd3) ai_y <= ai_y - 10'd3;
          end

          if (running && !is_paused) begin
            if (serve_ready) begin
              ball_x <= 10'd316;
              ball_y <= 10'd236;
              if (serve) begin
                serve_ready <= 1'b0;
                ball_dir_x <= serve_to_right;
                ball_dir_y <= ring_frame[0];
              end
            end else begin
              // Vertical motion and wall bounce.
              if (ball_dir_y) begin
                if (ball_y >= 10'd472) begin
                  ball_y <= 10'd472;
                  ball_dir_y <= 1'b0;
                end else ball_y <= ball_y + ball_speed_y_10;
              end else begin
                if (ball_y <= ball_speed_y_10) begin
                  ball_y <= 10'd0;
                  ball_dir_y <= 1'b1;
                end else ball_y <= ball_y - ball_speed_y_10;
              end

              // Horizontal motion and paddle/score handling.
              if (ball_dir_x) begin
                if (hit_right_x && hit_ai_y) begin
                  ball_dir_x <= 1'b0;
                  ball_x <= PADDLE_RIGHT_X - BALL_SIZE;
                  if (adaptive && ball_speed_x < 2'd3) ball_speed_x <= ball_speed_x + 2'd1;
                end else if (ball_x >= 10'd632) begin
                  human_score <= (human_score == 4'd15) ? 4'd15 : human_score + 4'd1;
                  serve_to_right <= 1'b0;
                  serve_ready <= 1'b1;
                  ball_speed_x <= 2'd1;
                  ball_speed_y <= 2'd1;
                end else begin
                  ball_x <= ball_x + ball_speed_x_10;
                end
              end else begin
                if (hit_left_x && hit_human_y) begin
                  ball_dir_x <= 1'b1;
                  ball_x <= PADDLE_LEFT_X + PADDLE_W;
                  if (adaptive && ball_speed_x < 2'd3) ball_speed_x <= ball_speed_x + 2'd1;
                end else if (ball_x <= ball_speed_x_10) begin
                  ai_score <= (ai_score == 4'd15) ? 4'd15 : ai_score + 4'd1;
                  serve_to_right <= 1'b1;
                  serve_ready <= 1'b1;
                  ball_speed_x <= 2'd1;
                  ball_speed_y <= 2'd1;
                end else begin
                  ball_x <= ball_x - ball_speed_x_10;
                end
              end
            end
          end
        end
      end
    end
  end

  // Rings preset geometry for the background.
  wire signed [10:0] cx = $signed({1'b0, hpos}) - 11'sd320;
  wire signed [10:0] cy = $signed({1'b0, vpos}) - 11'sd240;
  wire [9:0] abs_x = cx[10] ? (~cx[9:0] + 10'd1) : cx[9:0];
  wire [9:0] abs_y = cy[10] ? (~cy[9:0] + 10'd1) : cy[9:0];
  wire [9:0] max_d = (abs_x > abs_y) ? abs_x : abs_y;
  wire [9:0] min_d = (abs_x < abs_y) ? abs_x : abs_y;
  wire [9:0] radius = max_d + {1'b0, min_d[9:1]};
  wire [7:0] anim_offset = ring_frame[7:0];
  wire [7:0] ring_phase = radius[7:0] + anim_offset;

  wire human_paddle_px = (hpos >= PADDLE_LEFT_X) && (hpos < PADDLE_LEFT_X + PADDLE_W) &&
                         (vpos >= human_y) && (vpos < human_y + PADDLE_H);
  wire ai_paddle_px = (hpos >= PADDLE_RIGHT_X) && (hpos < PADDLE_RIGHT_X + PADDLE_W) &&
                      (vpos >= ai_y) && (vpos < ai_y + PADDLE_H);
  wire ball_px = (hpos >= ball_x) && (hpos < ball_x + BALL_SIZE) &&
                 (vpos >= ball_y) && (vpos < ball_y + BALL_SIZE);
  wire center_px = (hpos >= 319) && (hpos <= 320) && vpos[4];
  wire human_score_px = (vpos < 10'd8) && (hpos >= 10'd16) && (hpos < (10'd16 + human_score_w));
  wire ai_score_px = (vpos < 10'd8) && (hpos >= (10'd624 - ai_score_w)) && (hpos < 10'd624);

  reg [1:0] r_out;
  reg [1:0] g_out;
  reg [1:0] b_out;
  always @* begin
    r_out = ring_phase[5:4];
    g_out = ring_phase[6:5];
    b_out = ring_phase[7:6];
    if (!display_on) begin
      r_out = 2'b00; g_out = 2'b00; b_out = 2'b00;
    end else if (ball_px) begin
      r_out = 2'b11; g_out = 2'b11; b_out = 2'b00;
    end else if (human_paddle_px || ai_paddle_px) begin
      r_out = 2'b11; g_out = 2'b11; b_out = 2'b11;
    end else if (human_score_px || ai_score_px) begin
      r_out = 2'b00; g_out = 2'b11; b_out = 2'b00;
    end else if (center_px) begin
      r_out = 2'b01; g_out = 2'b01; b_out = 2'b01;
    end
  end

  assign uo_out[0] = r_out[1];
  assign uo_out[4] = r_out[0];
  assign uo_out[1] = g_out[1];
  assign uo_out[5] = g_out[0];
  assign uo_out[2] = b_out[1];
  assign uo_out[6] = b_out[0];
  assign uo_out[3] = vsync;
  assign uo_out[7] = hsync;

  assign uio_out = 8'b0;
  assign uio_oe = 8'b0;
  wire _unused = &{ena, uio_in, ring_phase[3:0], radius[9:8], min_d[0]};

endmodule
