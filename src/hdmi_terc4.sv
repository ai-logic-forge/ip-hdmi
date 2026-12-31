// HDMI 1.3 section 5.4.3. Symbols are serialized bit zero first.
module hdmi_terc4
(
     input  logic [3:0] data_i
    ,output logic [9:0] symbol_o
);
always_comb
begin
    case (data_i)
    4'h0: symbol_o = 10'b1010011100;
    4'h1: symbol_o = 10'b1001100011;
    4'h2: symbol_o = 10'b1011100100;
    4'h3: symbol_o = 10'b1011100010;
    4'h4: symbol_o = 10'b0101110001;
    4'h5: symbol_o = 10'b0100011110;
    4'h6: symbol_o = 10'b0110001110;
    4'h7: symbol_o = 10'b0100111100;
    4'h8: symbol_o = 10'b1011001100;
    4'h9: symbol_o = 10'b0100111001;
    4'ha: symbol_o = 10'b0110011100;
    4'hb: symbol_o = 10'b1011000110;
    4'hc: symbol_o = 10'b1010001110;
    4'hd: symbol_o = 10'b1001110001;
    4'he: symbol_o = 10'b0101100011;
    default: symbol_o = 10'b1011000011;
    endcase
end
endmodule
