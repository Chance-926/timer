`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module Name: key_filter
// Description: 按键消抖阵列。
//              集成了消除亚稳态、20ms防抖滤波、以及上升沿Tick提取功能。
//////////////////////////////////////////////////////////////////////////////////

module key_filter #(
    parameter KEY_WIDTH = 3 // 默认处理3个按键：S0, S2, S4
)(
    input  wire                 clk,       // 100MHz 系统主时钟
    input  wire                 rst_n,     // 异步复位，低电平有效
    input  wire                 tick_10ms, // 10ms 时基使能脉冲 (来自timebase_gen)
    input  wire [KEY_WIDTH-1:0] key_in,    // 外部物理按键输入 (手册说明：高电平有效) [cite: 107]
    
    output wire [KEY_WIDTH-1:0] key_pulse  // 输出干净的单周期脉冲 (高电平仅维持10ns)
);

    // =========================================================================
    // 阶段一：消除亚稳态 (双级触发器同步)
    // 作用：将外部人类的“异步”物理信号，强行拉入 FPGA 的 100MHz 同步时钟域
    // =========================================================================
    reg [KEY_WIDTH-1:0] key_sync_0;
    reg [KEY_WIDTH-1:0] key_sync_1;
    
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            key_sync_0 <= {KEY_WIDTH{1'b0}};
            key_sync_1 <= {KEY_WIDTH{1'b0}};
        end else begin
            key_sync_0 <= key_in;
            key_sync_1 <= key_sync_0; // “打两拍”
        end
    end

    // =========================================================================
    // 阶段二：20ms 防抖滤波 (基于 10ms 时基的移位寄存器)
    // 作用：过滤掉机械触点碰撞产生的 5~15ms 的电平毛刺
    // =========================================================================
    reg [KEY_WIDTH-1:0] key_samp_0;
    reg [KEY_WIDTH-1:0] key_samp_1;
    reg [KEY_WIDTH-1:0] key_stable;
    
    integer i;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            key_samp_0 <= {KEY_WIDTH{1'b0}};
            key_samp_1 <= {KEY_WIDTH{1'b0}};
            key_stable <= {KEY_WIDTH{1'b0}};
        end else if (tick_10ms) begin
            // 只有在 10ms 脉冲到来时，才执行“快照”采样
            key_samp_0 <= key_sync_1;
            key_samp_1 <= key_samp_0;
            
            // 核心滤波逻辑：如果连续两次 10ms 采样结果一模一样，才认为电平稳定了
            for (i = 0; i < KEY_WIDTH; i = i + 1) begin
                if (key_samp_0[i] == key_samp_1[i]) begin
                    key_stable[i] <= key_samp_0[i];
                end
            end
        end
    end

    // =========================================================================
    // 阶段三：边缘检测，产生单周期 Tick (Edge Detection)
    // 作用：无论把按键按住多久不松手，只输出一个 10ns 的触发脉冲
    // =========================================================================
    reg [KEY_WIDTH-1:0] key_stable_d0;
    
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            key_stable_d0 <= {KEY_WIDTH{1'b0}};
        end else begin
            // 这里的寄存器是在 100MHz 下全速奔跑的，没有 tick_10ms 条件！
            key_stable_d0 <= key_stable; 
        end
    end
    
    // 组合逻辑提取上升沿：当上一周期是 0，当前周期变成 1 时，脉冲置高
    assign key_pulse = key_stable & ~key_stable_d0;

endmodule