`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module Name: time_bcd_counter
// Description: 支持正向累加、预置数加载、反向倒数的 6 位 BCD 级联计数器。
//              范围：00:00:00 - 59:59:99
//////////////////////////////////////////////////////////////////////////////////

module time_bcd_counter (
    input  wire        clk,        // 100MHz 系统主时钟
    input  wire        rst_n,      // 异步复位，低电平有效
    input  wire        tick_10ms,  // 10ms 物理基准脉冲
    
    // 来自状态机 main_fsm
    input  wire        cnt_en,     // 计数使能：1为允许计数，0为暂停
    input  wire        cnt_dir,    // 计数方向：0为正数(秒表)，1为倒数(定时器)
    input  wire        load_en,    // 加载使能：用于载入倒计时初始值
    // 来自 timer_top （拨码开关）
    input  wire [23:0] load_data,  // 预置数数据 (格式：{分高,分低,秒高,秒低,毫秒高,毫秒低})


    // 输出给 seg_driver 和 lap_memory
    output wire [23:0] bcd_out,    // 输出给数码管或跑圈存储器的实时时间

    // 输出给 main_fsm
    output wire        alarm_flag  // 倒数到 00:00:00 的标志信号，反馈给状态机
);

    // 寄存器定义：6 位独立的 BCD 码
    reg [3:0] min_h, min_l; // 分：0~5, 0~9
    reg [3:0] sec_h, sec_l; // 秒：0~5, 0~9
    reg [3:0] ms_h,  ms_l;  // 10毫秒：0~9, 0~9 (即 0~990ms)

    // =========================================================================
    // 进位与借位条件生成 
    // =========================================================================
    // 正向进位条件 
    wire c_ms_l = cnt_en && (cnt_dir == 1'b0) && (ms_l  == 4'd9);
    wire c_ms_h = c_ms_l &&                      (ms_h  == 4'd9);
    wire c_sec_l= c_ms_h &&                      (sec_l == 4'd9);
    wire c_sec_h= c_sec_l&&                      (sec_h == 4'd5); // 注意秒高位逢 5 进位
    wire c_min_l= c_sec_h&&                      (min_l == 4'd9);

    // 反向借位条件 
    wire b_ms_l = cnt_en && (cnt_dir == 1'b1) && (ms_l  == 4'd0);
    wire b_ms_h = b_ms_l &&                      (ms_h  == 4'd0);
    wire b_sec_l= b_ms_h &&                      (sec_l == 4'd0);
    wire b_sec_h= b_sec_l&&                      (sec_h == 4'd0);
    wire b_min_l= b_sec_h&&                      (min_l == 4'd0);

    // =========================================================================
    // 核心时序逻辑：BCD 独立加减法
    // =========================================================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // 异步复位归零
            {min_h, min_l, sec_h, sec_l, ms_h, ms_l} <= 24'd0;
        end else if (load_en) begin
            // 预置数加载（优先级高于计数）：把外部设定的初始时间拍进来
            min_h <= load_data[23:20];
            min_l <= load_data[19:16];
            sec_h <= load_data[15:12];
            sec_l <= load_data[11:8];
            ms_h  <= load_data[7:4];
            ms_l  <= load_data[3:0];
        end else if (cnt_en && tick_10ms) begin
            // ----- 10ms 低位 (0~9) -----
            if (cnt_dir == 1'b0) begin
                ms_l <= (ms_l == 4'd9) ? 4'd0 : ms_l + 1'b1;
            end else begin
                ms_l <= (ms_l == 4'd0) ? 4'd9 : ms_l - 1'b1;
            end

            // ----- 100ms 高位 (0~9) -----
            if (c_ms_l)      ms_h <= (ms_h == 4'd9) ? 4'd0 : ms_h + 1'b1;
            else if (b_ms_l) ms_h <= (ms_h == 4'd0) ? 4'd9 : ms_h - 1'b1;

            // ----- 秒 低位 (0~9) -----
            if (c_ms_h)      sec_l <= (sec_l == 4'd9) ? 4'd0 : sec_l + 1'b1;
            else if (b_ms_h) sec_l <= (sec_l == 4'd0) ? 4'd9 : sec_l - 1'b1;

            // ----- 秒 高位 (0~5) -----
            if (c_sec_l)      sec_h <= (sec_h == 4'd5) ? 4'd0 : sec_h + 1'b1;
            else if (b_sec_l) sec_h <= (sec_h == 4'd0) ? 4'd5 : sec_h - 1'b1;

            // ----- 分 低位 (0~9) -----
            if (c_sec_h)      min_l <= (min_l == 4'd9) ? 4'd0 : min_l + 1'b1;
            else if (b_sec_h) min_l <= (min_l == 4'd0) ? 4'd9 : min_l - 1'b1;

            // ----- 分 高位 (0~5) -----
            if (c_min_l)      min_h <= (min_h == 4'd5) ? 4'd0 : min_h + 1'b1;
            else if (b_min_l) min_h <= (min_h == 4'd0) ? 4'd5 : min_h - 1'b1;
        end
    end

    // =========================================================================
    // 输出拼接与倒数归零报警
    // =========================================================================
    assign bcd_out = {min_h, min_l, sec_h, sec_l, ms_h, ms_l};
    
    // 如果所有位都变成了 0，并且当前处于倒数模式，则拉高报警标志
    assign alarm_flag = (bcd_out == 24'd0) && (cnt_dir == 1'b1);

endmodule