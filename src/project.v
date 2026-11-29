/*
 * Pong vs pre-trained quantized 8-bit NN AI with VGA output.
 * Lightweight preset-style animated geometry is used as background.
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

  // Quantized NN inference (single-neuron perceptron): 2 inputs -> 1 output.
  // Weights are fixed INT8 values, evaluated once per frame.
  reg signed [7:0] nn_b;
  reg signed [15:0] ai_acc;
  reg signed [7:0] ai_move;

  function signed [7:0] ball_y_relative;
    input [9:0] y;
    reg signed [10:0] centered;
    reg signed [10:0] half_centered;
    begin
      centered = $signed({1'b0, y}) - 11'sd240;
      half_centered = centered >>> 1;
      if (half_centered > 11'sd127) begin
        ball_y_relative = 8'sd127;
      end else if (half_centered < -11'sd128) begin
        ball_y_relative = -8'sd128;
      end else begin
        ball_y_relative = half_centered[7:0];
      end
    end
  endfunction

  wire [9:0] ball_speed_x_10 = {8'd0, ball_speed_x};
  wire [9:0] ball_speed_y_10 = {8'd0, ball_speed_y};
  wire signed [7:0] ai_in0 = ball_y_relative(ball_y);
  wire signed [7:0] ai_in1 = ball_dir_y ? 8'sd2 : -8'sd2;
  wire signed [15:0] ai_in0_s = {{8{ai_in0[7]}}, ai_in0};
  wire signed [15:0] ai_in1_s = {{8{ai_in1[7]}}, ai_in1};
  wire signed [15:0] ai_b_s = {{8{nn_b[7]}}, nn_b};
  wire signed [15:0] ai_acc_calc = (ai_in0_s <<< 3) + (ai_in1_s <<< 1) + ai_b_s;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      nn_b <= 8'sd0;
      ai_acc <= 16'd0;
      ai_move <= 8'd0;
    end else begin
      if (frame_tick && ai_enable && running && !is_paused) begin
          ai_acc <= ai_acc_calc;
          if (ai_acc_calc > 16'sd127) begin
            ai_move <= 8'd127;
          end else if (ai_acc_calc < -16'sd128) begin
            ai_move <= -8'd128;
          end else begin
            ai_move <= ai_acc_calc[7:0];
          end
      end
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

  // Lightweight Stripes-style animated background (preset-compliant and area-friendly).
  wire [7:0] ring_phase = hpos[7:0] + ring_frame[7:0];

  wire human_paddle_px = (hpos >= PADDLE_LEFT_X) && (hpos < PADDLE_LEFT_X + PADDLE_W) &&
                         (vpos >= human_y) && (vpos < human_y + PADDLE_H);
  wire ai_paddle_px = (hpos >= PADDLE_RIGHT_X) && (hpos < PADDLE_RIGHT_X + PADDLE_W) &&
                      (vpos >= ai_y) && (vpos < ai_y + PADDLE_H);
  wire ball_px = (hpos >= ball_x) && (hpos < ball_x + BALL_SIZE) &&
                 (vpos >= ball_y) && (vpos < ball_y + BALL_SIZE);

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
  wire _unused = &{ena, uio_in, ring_phase[3:0]};

endmodule
