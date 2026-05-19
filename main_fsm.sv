`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module Name: main_fsm
// Description: 秒表系统的中枢大脑（三段式状态机）。
//              统筹计数器、跑圈存储器、花样LED，并处理模式切换（正数/倒数）。
//////////////////////////////////////////////////////////////////////////////////

module main_fsm (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        tick_10ms,   // 物理基准（用于花样LED的闪烁节奏）
    
    // 来自 key_filter（绝对干净的单周期脉冲按键输入）
    input  wire        s0_pulse,    // 功能：停止 / 查阅 / 下一圈
    input  wire        s2_pulse,    // 功能：启动 / 恢复 / 退出查阅
    input  wire        s4_pulse,    // 功能：记录跑圈
    
    // 来自拨码开关（模式设定）
    input  wire        mode_sw,     // 1: 倒数定时器模式, 0: 正数秒表模式

    // 来自 time_bcd_counter
    input  wire        alarm_flag,  // 倒数归零报警标志
    // 来自 lap_memory
    input  wire [1:0]  read_index,  // 为了LED功能的实现，指示当前查阅的索引 (0~3) [cite: 855]
    

    // --- 对外控制指令输出 ---
    // 给 time_bcd_counter
    output wire        cnt_en,      // 给计数器的使能
    output wire        cnt_dir,     // 给计数器的方向 (0:加, 1:减)
    output wire        load_en,     // 给计数器的加载使能 (用于倒数预置)

    // 给 lap_memory
    output wire        lap_write_en,// 给跑圈存储器的写脉冲
    output wire        review_inc,  // 给跑圈存储器的翻页脉冲
    output wire        review_rst,  // 给跑圈存储器的复位脉冲

    // 给 seg_driver
    output wire        disp_mode,   // 给显示模块的画面选择 (0:看实时时间, 1:看跑圈时间)
    
    // 状态指示灯输出
    output reg  [7:0]  led_out      // 驱动物理 LED0-LED7
);

    // =========================================================================
    // 状态机编码 (采用独热码 One-Hot，利于 FPGA 底层综合优化)
    // =========================================================================
    localparam IDLE   = 6'b000001;
    localparam RUN_UP = 6'b000010;
    localparam RUN_DN = 6'b000100;
    localparam STOP   = 6'b001000;
    localparam REVIEW = 6'b010000;
    localparam ALARM  = 6'b100000;

    reg [5:0] current_state;
    reg [5:0] next_state;

    // =========================================================================
    // 第一段：状态寄存器 (同步时序逻辑)
    // =========================================================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) current_state <= IDLE;
        else        current_state <= next_state;
    end

    // =========================================================================
    // 第二段：下一状态组合逻辑 (决定路线图)
    // =========================================================================
    always @(*) begin
        next_state = current_state; // 默认保持当前状态
        
        case (current_state)
            IDLE: begin
                if (s2_pulse) begin
                    // 根据拨码开关决定去正数还是倒数
                    next_state = mode_sw ? RUN_DN : RUN_UP; 
                end
            end
            
            RUN_UP: begin
                if (s0_pulse) next_state = STOP;
            end
            
            RUN_DN: begin
                if (alarm_flag)   next_state = ALARM; // 优先响应倒数归零
                else if (s0_pulse) next_state = STOP;
            end
            
            STOP: begin
                if (s2_pulse)      next_state = mode_sw ? RUN_DN : RUN_UP; // 恢复
                else if (s0_pulse) next_state = REVIEW; // 进入查阅
            end
            
            REVIEW: begin
                // 在查阅模式下，按下 S2 退出查阅，回到空闲状态重置
                if (s2_pulse) next_state = IDLE;
            end
            
            ALARM: begin
                // 报警完毕后，按任意操作键回到空闲
                if (s0_pulse || s2_pulse) next_state = IDLE;
            end
            
            default: next_state = IDLE;
        endcase
    end

    // =========================================================================
    // 第三段 (变体)：指令脉冲与控制信号输出
    // 工业级精髓：利用当前状态与输入脉冲直接“与”操作，生成绝对无毛刺的单周期指令
    // =========================================================================
    // 计数器控制
    assign cnt_en   = (current_state == RUN_UP) || (current_state == RUN_DN);
    assign cnt_dir  = (current_state == RUN_DN);
    // 在空闲且为倒数模式时，持续允许外部拨码开关载入预定时间
    assign load_en  = (current_state == IDLE) && mode_sw; 

    // 跑圈存储器控制
    assign lap_write_en = ((current_state == RUN_UP) || (current_state == RUN_DN)) && s4_pulse;
    assign review_inc   = (current_state == REVIEW) && s0_pulse;
    // 刚从 STOP 迈入 REVIEW 的那一瞬间，发出复位脉冲，让查阅指针归零
    assign review_rst   = (current_state == STOP) && s0_pulse && (next_state == REVIEW);

    // 显示画面控制
    assign disp_mode    = (current_state == REVIEW);

    // =========================================================================
    // 附加控制：LED 花样状态灯 (时序逻辑)
    // 满足作业要求："通过LED0-LED7不同的花样灯显示计时、停止状态"
    // =========================================================================
    reg [4:0] led_tick_cnt; // 用 10ms 产生更慢的节奏（比如 200ms）
    wire led_beat = (led_tick_cnt == 5'd19) && tick_10ms;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            led_tick_cnt <= 5'd0;
            led_out      <= 8'b0000_0000;
        end else begin
            if (tick_10ms) begin
                led_tick_cnt <= (led_tick_cnt == 5'd19) ? 5'd0 : led_tick_cnt + 1'b1;
            end
            
            case (current_state)
                IDLE:   led_out <= 8'b0000_0000;       // 空闲：全灭
                STOP:   led_out <= 8'b1111_1111;       // 停止：全亮

                REVIEW: led_out <= (8'b0000_0001 << read_index);    // 查阅：逐位亮
                
                ALARM: begin                           // 报警：爆闪
                    if (led_beat) begin
                        // 逻辑：如果当前不是全灭，就强制全灭；如果是全灭，就强制全亮。
                        led_out <= (led_out == 8'h00) ? 8'hFF : 8'h00; 
                    end
                end

               RUN_UP, RUN_DN: begin                  // 计时中：流水灯
                    if (led_beat) begin
                        // 逻辑：如果带着空闲(全灭 8'h00)或停止(全亮 8'hFF)的残影进入流水状态，将其初始化为流水灯的起点。
                        if (led_out == 8'h00 || led_out == 8'hFF) 
                            led_out <= 8'b0000_0001;
                        else                         
                            led_out <= {led_out[6:0], led_out[7]}; // 正常的循环移位
                    end
                end

                default: led_out <= 8'b0000_0000;
            endcase
        end
    end

endmodule