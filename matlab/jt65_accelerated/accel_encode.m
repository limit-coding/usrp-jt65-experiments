function [gray,codeword]=accel_encode(message)
persistent enc
if isempty(enc)
    c=accel_config;
    enc=comm.RSEncoder('CodewordLength',63,'MessageLength',12, ...
        'GeneratorPolynomialSource','Property','GeneratorPolynomial',c.generator, ...
        'PrimitivePolynomialSource','Property','PrimitivePolynomial',c.primitive);
end
codeword=flipud(enc(flipud(double(message(:)))));
interleaved=reshape(reshape(codeword,7,9).',[],1);
gray=bitxor(interleaved,bitshift(interleaved,-1));
end
